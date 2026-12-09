import SwiftUI
import AnnoteCore

/// The picture shown while the model groups a project into themes (PRD 5.9). It uses the project's own items: their thumbnails drift
/// loose across a field, gather around three soft clusters, and drift apart again, each a little out of step with the next.
/// It decorates and says nothing, so the words ("Finding themes") sit under it and VoiceOver reads only those.
/// It is not progress: the model reports none. With Reduce Motion on it stands still, gathered.
struct LibraryThemesLoading: View {
    let items: [Item]
    let vault: Vault
    /// How many were read, when that was not all of them. Said in words under the picture.
    var read: AskState.Read?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tileWidth: CGFloat = 54, height: CGFloat = 190, clusters = 3
    private var tiles: [Item] { Array(items.prefix(15)) }

    var body: some View {
        VStack(spacing: 14) {
            Group {
                if reduceMotion { field(at: 0, gathered: true) }
                else { TimelineView(.animation(minimumInterval: 1.0 / 30)) { field(at: $0.date.timeIntervalSinceReferenceDate, gathered: false) } }
            }
            .frame(height: height).frame(maxWidth: 560)
            .accessibilityHidden(true)
            VStack(spacing: 3) {
                Text(Words.Library.findingThemes).font(.system(size: 15)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                if let r = read { Text(Words.Library.askingModel(r.used, r.total)).font(.system(size: 12)).foregroundStyle(Color(nsColor: .tertiaryLabelColor)) }
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently)
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }

    // MARK: the field

    /// How far along its loop a tile is: 0 loose, 1 gathered. Each tile is offset a little, so they never move as one.
    private func gather(_ i: Int, _ t: TimeInterval, _ still: Bool) -> Double {
        if still { return 1 }
        let phase = t / 7.0 + Double(i) * 0.035
        let wave = (1 - cos(2 * .pi * phase)) / 2                      // 0 to 1 and back, smooth at both ends
        return wave * wave * (3 - 2 * wave)                            // smoothstep: lingers loose, lingers gathered
    }

    private func field(at t: TimeInterval, gathered still: Bool) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                // A soft glow under each cluster, strongest when its tiles are close.
                ForEach(0..<clusters, id: \.self) { c in
                    let mean = tiles.indices.filter { $0 % clusters == c }.map { gather($0, t, still) }
                    let near = mean.isEmpty ? 0 : mean.reduce(0, +) / Double(mean.count)
                    Circle().fill(RadialGradient(colors: [Color.accentColor.opacity(0.16 * near), .clear], center: .center, startRadius: 0, endRadius: 70))
                        .frame(width: 150, height: 150).position(center(c, w, h))
                }
                ForEach(Array(tiles.enumerated()), id: \.element.id) { i, item in
                    let k = gather(i, t, still)
                    let from = loose(i, t, w, h, still), to = tight(i, w, h)
                    LibraryItemCard(item: item, vault: vault, maxPixel: 128).frame(width: tileWidth)
                        .shadow(color: .black.opacity(0.10), radius: 4, y: 1.5)
                        .opacity(0.62 + 0.38 * k)
                        .scaleEffect(0.9 + 0.1 * k)
                        .position(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
                }
            }
            .frame(width: w, height: h)
            // Tiles fade out at the left and right edge, so the field has no hard sides.
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08), .init(color: .black, location: 0.92), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
    }

    private func center(_ c: Int, _ w: CGFloat, _ h: CGFloat) -> CGPoint { CGPoint(x: w * (0.2 + 0.3 * CGFloat(c)), y: h * 0.5) }

    /// Where a tile rests when gathered: stacked loosely around its cluster's centre, never in a grid.
    private func tight(_ i: Int, _ w: CGFloat, _ h: CGFloat) -> CGPoint {
        let c = i % clusters, slot = i / clusters
        let ring: [(CGFloat, CGFloat)] = [(0, 0), (-16, -14), (15, -10), (-12, 15), (17, 13), (0, -28)]
        let o = ring[slot % ring.count], mid = center(c, w, h)
        return CGPoint(x: mid.x + o.0, y: mid.y + o.1)
    }

    /// Where a tile is when loose: a fixed scatter from the item's place in the list, plus a slow drift so it is never still.
    private func loose(_ i: Int, _ t: TimeInterval, _ w: CGFloat, _ h: CGFloat, _ still: Bool) -> CGPoint {
        let a = Double(i + 1) * 0.6180339887, b = Double(i + 1) * 0.7548776662          // golden-ratio sequences, so the spread is even
        let x = CGFloat(a - floor(a)) * (w - 80) + 40, y = CGFloat(b - floor(b)) * (h - 60) + 30
        if still { return CGPoint(x: x, y: y) }
        return CGPoint(x: x + CGFloat(sin(t * 0.5 + Double(i) * 1.7)) * 10, y: y + CGFloat(cos(t * 0.4 + Double(i) * 2.3)) * 8)
    }
}
