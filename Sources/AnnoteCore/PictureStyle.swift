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
    public init(from: CGPoint, to: CGPoint, stops: [Stop], glows: [Glow] = []) { self.from = from; self.to = to; self.stops = stops; self.glows = glows }

    /// True for a pale backdrop. A dark hairline shows on it, and a light one on a dark backdrop.
    public var isLight: Bool { stops.isEmpty ? true : stops.map(\.color.luma).reduce(0, +) / Double(stops.count) > 0.6 }
}

public enum PictureBackground: Equatable, Sendable, Codable {
    case preset(Preset)
    case color(RGB)

    /// The swatches, in the order they are drawn. A twelfth tile (the colour well) follows them.
    public enum Preset: String, CaseIterable, Sendable, Codable {
        case mist, paper, blush, sand, slate, dusk, cobalt, aurora, ember, ink, black

        /// Spoken only (VoiceOver and the tooltip). A swatch draws no word.
        public var title: String {
            switch self {
            case .mist: return "Mist"; case .paper: return "Paper"; case .blush: return "Blush"; case .sand: return "Sand"
            case .slate: return "Slate"; case .dusk: return "Dusk"; case .cobalt: return "Cobalt"; case .aurora: return "Aurora"
            case .ember: return "Ember"; case .ink: return "Ink"; case .black: return "Black"
            }
        }

        public var backdrop: Backdrop {
            let down = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)), diagonal = (CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1))
            func s(_ hex: UInt32, _ at: Double) -> Backdrop.Stop { .init(RGB(hex: hex), at: at) }
            func g(_ x: Double, _ y: Double, _ r: Double, _ hex: UInt32, _ a: Double) -> Backdrop.Glow { .init(x: x, y: y, radius: r, color: RGB(hex: hex), alpha: a) }
            switch self {
            case .mist:    return Backdrop(from: down.0, to: down.1, stops: [s(0xF5F6F8, 0), s(0xE1E4E9, 1)], glows: [g(0.2, 0.1, 0.7, 0xFFFFFF, 0.8)])
            case .paper:   return Backdrop(from: down.0, to: down.1, stops: [s(0xFFFFFF, 0), s(0xEDEDEB, 1)])
            case .blush:   return Backdrop(from: diagonal.0, to: diagonal.1, stops: [s(0xF8E9E6, 0), s(0xE9DCEC, 1)], glows: [g(0.15, 0.1, 0.6, 0xFFD3C2, 0.6)])
            case .sand:    return Backdrop(from: down.0, to: down.1, stops: [s(0xF1E9DC, 0), s(0xD8C7AD, 1)], glows: [g(0.85, 0.1, 0.6, 0xFFF4DE, 0.7)])
            case .slate:   return Backdrop(from: down.0, to: down.1, stops: [s(0x232B38, 0), s(0x3E4B5F, 1)], glows: [g(0.2, 0.0, 0.7, 0x7B8DA8, 0.25)])
            case .dusk:    return Backdrop(from: diagonal.0, to: diagonal.1, stops: [s(0x2A3347, 0), s(0x9AA4B8, 1)], glows: [g(0.9, 0.9, 0.6, 0xD6DCE8, 0.35)])
            case .cobalt:  return Backdrop(from: down.0, to: down.1, stops: [s(0x081B4B, 0), s(0x2A5BE6, 1)], glows: [g(0.5, 1.0, 0.8, 0x6FA0FF, 0.45)])
            case .aurora:  return Backdrop(from: diagonal.0, to: diagonal.1, stops: [s(0x160F38, 0), s(0x4B34A3, 1)], glows: [g(0.85, 0.15, 0.55, 0xFF7AC6, 0.45), g(0.1, 0.95, 0.6, 0x4DD9E8, 0.30)])
            case .ember:   return Backdrop(from: diagonal.0, to: diagonal.1, stops: [s(0x1E1612, 0), s(0x6B4A32, 1)], glows: [g(0.9, 0.2, 0.5, 0x3F6BFF, 0.35), g(0.1, 0.9, 0.5, 0xFFB470, 0.30)])
            case .ink:     return Backdrop(from: diagonal.0, to: diagonal.1, stops: [s(0x0B0B0C, 0), s(0x1D1D21, 1)], glows: [g(0.15, 0.1, 0.8, 0xFFFFFF, 0.10)])
            case .black:   return Backdrop(from: down.0, to: down.1, stops: [s(0x0A0A0A, 0), s(0x0A0A0A, 1)])
            }
        }
    }

    public var backdrop: Backdrop {
        switch self {
        case .preset(let p): return p.backdrop
        case .color(let c): return Backdrop(from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1), stops: [.init(c, at: 0), .init(c, at: 1)])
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
