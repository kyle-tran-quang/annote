import SwiftUI

/// Wraps its children onto lines, left to right. Used for the Themes clusters and the Ask suggestions.
struct LibraryFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    var centered = false

    private typealias Line = [(index: Int, size: CGSize)]

    private func lines(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var out: [Line] = [[]]
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size: CGSize = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { out.append([]); x = 0 }
            out[out.count - 1].append((index: i, size: size)); x += size.width + spacing
        }
        return out.filter { !$0.isEmpty }
    }
    private func lineWidth(_ l: Line) -> CGFloat {
        var sum: CGFloat = 0
        for item in l { sum += item.size.width }
        return sum + spacing * CGFloat(max(0, l.count - 1))
    }
    private func lineHeight(_ l: Line) -> CGFloat {
        var tallest: CGFloat = 0
        for item in l { tallest = max(tallest, item.size.height) }
        return tallest
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w: CGFloat = proposal.width ?? .infinity
        let ls: [Line] = lines(subviews, width: w)
        // Written out with the types named: the one-line version took the compiler about 1.6 s to type-check.
        var heights: CGFloat = 0
        var used: CGFloat = 0
        for l in ls { heights += lineHeight(l); used = max(used, lineWidth(l)) }
        let h: CGFloat = heights + lineSpacing * CGFloat(max(0, ls.count - 1))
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
