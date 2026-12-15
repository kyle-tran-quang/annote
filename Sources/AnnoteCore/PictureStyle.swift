import Foundation
import CoreGraphics

// The picture editor's look (PRD 5.24). Pure numbers: no AppKit, no drawing. `PictureRenderer` (in AnnoteApp) draws what this describes,
// and the live preview and the saved file both come from the same `layout(for:)`, so what is on screen is what lands in Downloads.

public struct RGB: Equatable, Sendable, Codable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    /// 0xRRGGBB.
    public init(hex: UInt32) { self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255) }
    /// Rec. 709 luma, 0 (black) to 1 (white). Only used to pick a hairline that shows on this colour.
    public var luma: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// A colour from OKLCH: perceptual lightness (0 to 1), chroma (0 is grey, about 0.04 is a tint, above 0.15 is vivid) and hue in degrees.
    /// The backdrops are written in these numbers because they say what a colour looks like. Hex does not: two hexes of the same chroma
    /// look equally loud, and two of different chroma do not. Maths is Bjorn Ottosson's OKLab. A value outside sRGB is clipped per channel,
    /// which no backdrop here reaches (a check holds their chroma down).
    public init(L: Double, C: Double, H: Double) {
        let h = H * .pi / 180, a = C * cos(h), b = C * sin(h)
        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b
        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
        func encode(_ c: Double) -> Double {
            let x = min(max(c, 0), 1)
            return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        self.init(encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                  encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                  encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }

    /// The same colour as OKLCH. Hue means nothing when chroma is near 0.
    public var oklch: (L: Double, C: Double, H: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = linear(self.r), g = linear(self.g), b = linear(self.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var hue = atan2(bb, a) * 180 / .pi
        if hue < 0 { hue += 360 }
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, (a * a + bb * bb).squareRoot(), hue)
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
    public var isLight: Bool { stops.isEmpty ? true : stops.map(\.color.luma).reduce(0, +) / Double(stops.count) > 0.6 }

    /// `steps` stops from `a` to `b`, mixed in OKLCH (the hue takes the short way round) and eased, so the gradient leaves and arrives
    /// gently. A straight line between two stops shows its two ends as faint bands. This does not. A grey end has no hue, so it takes the other's.
    public static func ramp(_ a: RGB, _ b: RGB, steps: Int = 7) -> [Stop] {
        let x = a.oklch, y = b.oklch
        let hx = x.C < 0.002 ? y.H : x.H, hy = y.C < 0.002 ? x.H : y.H
        var dh = hy - hx
        if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        return (0..<max(steps, 2)).map { i in
            let t = Double(i) / Double(max(steps, 2) - 1), e = t * t * (3 - 2 * t)
            let hue = (hx + dh * e + 360).truncatingRemainder(dividingBy: 360)
            return Stop(RGB(L: x.L + (y.L - x.L) * e, C: x.C + (y.C - x.C) * e, H: hue), at: t)
        }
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

        /// Presets from earlier builds, and the one that stands in for each, so a look stored before keeps its sliders.
        static let retired: [String: Preset] = ["blush": .clay, "slate": .graphite, "dusk": .fog, "cobalt": .midnight, "aurora": .midnight, "ember": .umber, "ink": .graphite]

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Preset(rawValue: raw) ?? Preset.retired[raw] ?? .mist
        }

        /// Spoken only (VoiceOver and the tooltip). A swatch draws no word.
        public var title: String {
            switch self {
            case .mist: return "Mist"; case .paper: return "Paper"; case .sand: return "Sand"; case .clay: return "Clay"
            case .sage: return "Sage"; case .fog: return "Fog"; case .graphite: return "Graphite"; case .midnight: return "Midnight"
            case .forest: return "Forest"; case .umber: return "Umber"; case .black: return "Black"
            }
        }

        public var backdrop: Backdrop {
            let down = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)), diagonal = (CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1))
            func c(_ L: Double, _ C: Double, _ H: Double) -> RGB { RGB(L: L, C: C, H: H) }
            func g(_ x: Double, _ y: Double, _ r: Double, _ color: RGB, _ a: Double) -> Backdrop.Glow { .init(x: x, y: y, radius: r, color: color, alpha: a) }
            func ramp(_ a: RGB, _ b: RGB) -> [Backdrop.Stop] { Backdrop.ramp(a, b) }
            switch self {
            // Light. Pale ground, one soft light from a top corner.
            case .mist:
                return Backdrop(from: down.0, to: down.1, stops: ramp(c(0.975, 0.003, 262), c(0.915, 0.008, 258)),
                                glows: [g(0.2, 0.05, 0.85, c(1, 0, 90), 0.85)], grain: 0.30, shadow: c(0.20, 0.012, 262))
            case .paper:
                return Backdrop(from: down.0, to: down.1, stops: ramp(c(1, 0, 90), c(0.955, 0.004, 85)), grain: 0.25, shadow: c(0.20, 0.004, 85))
            case .sand:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.955, 0.014, 84), c(0.865, 0.032, 74)),
                                glows: [g(0.85, 0.05, 0.8, c(0.985, 0.012, 90), 0.75)], grain: 0.40, shadow: c(0.22, 0.035, 70))
            // Mid tones. Dusty, never bright: a light screenshot sits on these like a print on a coloured wall.
            case .clay:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.875, 0.030, 55), c(0.735, 0.052, 42)),
                                glows: [g(0.15, 0.05, 0.85, c(0.94, 0.035, 72), 0.60)], grain: 0.45, shadow: c(0.22, 0.050, 40))
            case .sage:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.905, 0.016, 148), c(0.765, 0.034, 156)),
                                glows: [g(0.15, 0.05, 0.85, c(0.96, 0.022, 120), 0.60)], grain: 0.45, shadow: c(0.22, 0.040, 155))
            case .fog:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.915, 0.014, 235), c(0.745, 0.038, 250)),
                                glows: [g(0.85, 0.05, 0.85, c(0.975, 0.012, 215), 0.65)], grain: 0.45, shadow: c(0.22, 0.045, 255))
            // Dark. Lifted charcoal, not black, with the light just catching the top. Chroma stays under 0.05.
            case .graphite:
                return Backdrop(from: down.0, to: down.1, stops: ramp(c(0.31, 0.010, 262), c(0.205, 0.008, 270)),
                                glows: [g(0.2, 0.0, 0.8, c(0.62, 0.020, 255), 0.22)], grain: 0.55, shadow: c(0.06, 0.010, 265))
            case .midnight:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.30, 0.045, 262), c(0.185, 0.032, 268)),
                                glows: [g(0.85, 0.05, 0.85, c(0.58, 0.060, 250), 0.22)], grain: 0.55, shadow: c(0.06, 0.030, 265))
            case .forest:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.30, 0.036, 160), c(0.185, 0.022, 168)),
                                glows: [g(0.15, 0.05, 0.85, c(0.58, 0.050, 145), 0.20)], grain: 0.55, shadow: c(0.06, 0.022, 165))
            case .umber:
                return Backdrop(from: diagonal.0, to: diagonal.1, stops: ramp(c(0.30, 0.030, 58), c(0.19, 0.020, 50)),
                                glows: [g(0.85, 0.05, 0.85, c(0.62, 0.055, 68), 0.20)], grain: 0.55, shadow: c(0.06, 0.020, 50))
            case .black:
                return Backdrop(from: down.0, to: down.1, stops: [.init(c(0.14, 0, 90), at: 0), .init(c(0.14, 0, 90), at: 1)])
            }
        }
    }

    public var backdrop: Backdrop {
        switch self {
        case .preset(let p): return p.backdrop
        case .color(let c): return Backdrop(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1), stops: [.init(c, at: 0), .init(c, at: 1)])
        // The picture itself is drawn by the renderer from the file. This is what stands in when the file cannot be read: a plain pale ground.
        case .image: return Backdrop(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1), stops: [.init(RGB(L: 0.93, C: 0, H: 90), at: 0), .init(RGB(L: 0.93, C: 0, H: 90), at: 1)])
        }
    }
}

public enum PictureSize: String, CaseIterable, Sendable, Codable {
    case auto, wide, standard, square, custom
    /// Width over height. nil for Auto (the picture and its padding decide) and Custom (the person types it).
    public var ratio: CGFloat? {
        switch self { case .wide: return 16.0 / 9; case .standard: return 4.0 / 3; case .square: return 1; case .auto, .custom: return nil }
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

    /// Out of range values (a typed size, a hand edited default) are pulled in.
    public func clamped() -> PictureStyle {
        var s = self
        func c(_ v: Double) -> Double { min(max(v.isFinite ? v : 0, 0), 100) }
        s.padding = c(padding); s.corners = c(corners); s.shadow = c(shadow); s.softness = c(softness); s.distance = c(distance)
        s.customWidth = min(max(customWidth, Self.customRange.lowerBound), Self.customRange.upperBound)
        s.customHeight = min(max(customHeight, Self.customRange.lowerBound), Self.customRange.upperBound)
        // A name that is not one this app makes could be a path. A hand edited default never reaches outside the backgrounds folder.
        if case .image(let name) = s.background, !BackgroundLibrary.isValid(name) { s.background = PictureStyle().background }
        return s
    }

    /// Where everything goes for a picture of `picture` pixels. All numbers are pixels of the saved file, with the origin at the top left.
    /// Padding, corners and the shadow are fractions of the picture as it is drawn, so one setting looks the same on a small and a large picture.
    public func layout(for picture: CGSize) -> PictureLayout {
        let st = clamped()
        let pw = max(1, picture.width), ph = max(1, picture.height)
        let long = max(pw, ph)
        let f = CGFloat(st.padding / 100 * 0.25)
        var scale: CGFloat = 1
        var canvas: CGSize
        switch st.size {
        case .custom:
            let w = CGFloat(st.customWidth), h = CGFloat(st.customHeight)
            scale = min(w / (pw + 2 * f * long), h / (ph + 2 * f * long))
            canvas = CGSize(width: w, height: h)
        default:
            let pad = (f * long).rounded()
            let content = CGSize(width: pw + 2 * pad, height: ph + 2 * pad)
            if let r = st.size.ratio {
                canvas = content.width / content.height < r ? CGSize(width: ceil(content.height * r), height: content.height) : CGSize(width: content.width, height: ceil(content.width / r))
            } else { canvas = content }
        }
        var dw = max(1, (pw * scale).rounded()), dh = max(1, (ph * scale).rounded())
        var rect = CGRect(x: ((canvas.width - dw) / 2).rounded(), y: ((canvas.height - dh) / 2).rounded(), width: dw, height: dh)

        let alpha = CGFloat(st.shadow / 100 * 0.55)
        var blur = CGFloat(st.softness / 100 * 0.08) * max(dw, dh)
        var offset = CGFloat(st.distance / 100 * 0.05) * max(dw, dh)
        var radius = min(CGFloat(st.corners / 100 * 0.10) * min(dw, dh), min(dw, dh) / 2)

        // A very large picture with a lot of padding is brought down to the side limit, everything together.
        let longest = max(canvas.width, canvas.height)
        if longest > Self.maxSide {
            let k = Self.maxSide / longest
            canvas = CGSize(width: (canvas.width * k).rounded(), height: (canvas.height * k).rounded())
            dw = max(1, (dw * k).rounded()); dh = max(1, (dh * k).rounded())
            rect = CGRect(x: ((canvas.width - dw) / 2).rounded(), y: ((canvas.height - dh) / 2).rounded(), width: dw, height: dh)
            blur *= k; offset *= k; radius *= k
        }
        return PictureLayout(canvas: canvas, picture: rect, radius: radius, shadowAlpha: alpha, shadowBlur: blur, shadowOffset: offset)
    }
}

public struct PictureLayout: Equatable, Sendable {
    public var canvas: CGSize
    public var picture: CGRect
    public var radius: CGFloat
    /// The soft shadow. A second, tighter one is drawn under it from these (a quarter of the blur and offset, 70% of the strength).
    public var shadowAlpha: CGFloat, shadowBlur: CGFloat, shadowOffset: CGFloat
}

/// Where an edited picture is saved and what it is called. Pure, so a check can try the naming without touching the disk.
public enum PictureExport {
    /// "Annote 112.png", then "Annote 112 2.png", "Annote 112 3.png" when the name is taken. The item number leads, like every comment.
    public static func fileName(for id: Int, isTaken: (String) -> Bool) -> String {
        var n = 1
        while true {
            let name = n == 1 ? "Annote \(id).png" : "Annote \(id) \(n).png"
            if !isTaken(name) || n > 999 { return name }
            n += 1
        }
    }
    /// 1,586 x 1,026 as the editor reads it out: thousands separated, a plain x between (the same as an Image item's size).
    public static func readout(_ size: CGSize) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.groupingSeparator = ","
        func s(_ v: CGFloat) -> String { f.string(from: NSNumber(value: Int(v.rounded()))) ?? "\(Int(v.rounded()))" }
        return "\(s(size.width)) x \(s(size.height))"
    }
}
