import SwiftUI

/// Wraps its children onto lines, left to right. Used for the Themes clusters and the Ask suggestions.
struct LibraryFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    var centered = false

    private func lines(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var out: [[(Int, CGSize)]] = [[]], x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { out.append([]); x = 0 }
            out[out.count - 1].append((i, size)); x += size.width + spacing
        }
        return out.filter { !$0.isEmpty }.map { $0.map { (index: $0.0, size: $0.1) } }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        let ls = lines(subviews, width: w)
        let h = ls.map { $0.map(\.size.height).max() ?? 0 }.reduce(0, +) + lineSpacing * CGFloat(max(0, ls.count - 1))
        let used = ls.map { l in l.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, l.count - 1)) }.max() ?? 0
        return CGSize(width: w.isFinite ? w : used, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for l in lines(subviews, width: bounds.width) {
            let lineW = l.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, l.count - 1))
            var x = bounds.minX + (centered ? max(0, (bounds.width - lineW) / 2) : 0)
            let h = l.map(\.size.height).max() ?? 0
            for (i, size) in l {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += h + lineSpacing
        }
    }
}
