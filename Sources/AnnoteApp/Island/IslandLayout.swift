import AppKit
import AnnoteCore

/// What the note card previews. Frame and Image show the picture, Text the quote, Build the changed files, Note nothing (PRD 5.2).
enum CardPreview: Equatable {
    case none, image, quote, files
    init(_ item: Item?) {
        guard let item else { self = .none; return }
        switch item.kind {
        case .frame, .image: self = item.image == nil ? .none : .image
        case .text: self = (item.props.quote ?? "").isEmpty ? .none : .quote
        case .build: self = (item.props.files ?? []).isEmpty ? .none : .files
        case .note: self = .none
        }
    }
    var height: CGFloat {
        switch self { case .none: 0; case .image: 150; case .quote, .files: 64 }
    }
}

/// Everything the size of the island depends on, as plain values so the sizes can be checked without a window.
struct LayoutInput: Equatable {
    var view: IslandView
    var title: String               // the active project, for the collapsed pill
    var preview: CardPreview = .none
    var framed = false              // a Frame card carries one more line: the Figma file it is linked to
    /// Autohide: the resting island is not drawn. The size is NOT affected, so the window is never zero-sized.
    var hidden = false
}

/// One function gives the size of every state. The controller sizes the window with it and the root view sizes its content with it,
/// so the two cannot drift. Content is laid out from the top, below the notch band when the presentation is a notch.
enum IslandLayout {
    static let side: CGFloat = 16
    static let bottom: CGFloat = 16
    static let cardWidth: CGFloat = 440, panelWidth: CGFloat = 500, peekWidth: CGFloat = 460, errorWidth: CGFloat = 380
    static let panelBodyHeight: CGFloat = 430
    static let headerHeight: CGFloat = 24, fieldHeight: CGFloat = 36, linkedHeight: CGFloat = 16, gap: CGFloat = 12
    static let toastHeight: CGFloat = 40
    /// The Undo button beside a message: its label and padding, and the gap before it.
    static let undoButtonWidth: CGFloat = 64
    static let actionHeight: CGFloat = 28, actionGap: CGFloat = 8, cardBottom: CGFloat = 12

    /// Where the first line of content starts. In the notch presentation nothing is drawn in the hardware notch band.
    static func topPad(_ style: IslandStyle) -> CGFloat { style.topInset + (style.isNotch ? 10 : 14) }

    /// The collapsed pill shows at most four words (AGENTS.md collapsed budget). The project name is the only thing in it.
    static func collapsedName(_ title: String) -> String { title.split(whereSeparator: \.isWhitespace).prefix(4).joined(separator: " ") }

    static func size(_ i: LayoutInput, _ style: IslandStyle) -> CGSize {
        let top = topPad(style)
        switch i.view {
        case .collapsed:
            if style.isNotch { return style.notchSize }
            return CGSize(width: min(220, max(96, textWidth(collapsedName(i.title), 12, .medium) + 32)), height: IslandMetrics.pillHeight)
        case .peek:
            // The project line, then one row of key caps and buttons. The row is a fixed height, so nothing here depends on text wrapping.
            return CGSize(width: peekWidth, height: top + 20 + 8 + actionHeight + 14)
        case .selecting:
            return CGSize(width: max(280, textWidth(Words.dragOrClick, 13, .medium) + 56), height: style.topInset + toastHeight)
        case .confirm(let s):
            return CGSize(width: max(200, textWidth(s, 13, .medium) + 56), height: style.topInset + toastHeight)
        case .undo(let s):
            // One line and one button, in a row: the message at the left, Undo at the right. Wide enough for the message and the button.
            return CGSize(width: max(240, textWidth(s, 13, .medium) + 56 + undoButtonWidth), height: style.topInset + toastHeight)
        case .nudge(let m):
            let text = textHeight(Words.nudgeLine(m), 13, .regular, width: errorWidth - 2 * side)
            return CGSize(width: errorWidth, height: top + text + gap + 28 + bottom)
        case .error(let e):
            let text = textHeight(e.text, 13, .regular, width: errorWidth - 2 * side)
            return CGSize(width: errorWidth, height: top + text + gap + 28 + bottom)
        case .card:
            var h = top + headerHeight
            if i.framed { h += 8 + linkedHeight }
            if i.preview != .none { h += gap + i.preview.height }
            h += gap + fieldHeight + actionGap + actionHeight + cardBottom
            return CGSize(width: cardWidth, height: h)
        case .panel:
            return CGSize(width: panelWidth, height: style.topInset + panelBodyHeight)
        }
    }

    /// The one size the hosting view always has (see `IslandClipView`). Larger than every state, so nothing is ever cut by it.
    static func hostSize(_ style: IslandStyle) -> CGSize {
        CGSize(width: max(panelWidth, peekWidth, cardWidth, errorWidth) + 60, height: style.topInset + panelBodyHeight + 60)
    }

    /// The panel frame in screen coordinates (origin at the bottom left). Top centre. The notch hangs from the top edge,
    /// the island floats `style.topGap` below it.
    static func frame(size: CGSize, screen: CGRect, style: IslandStyle) -> CGRect {
        CGRect(x: screen.midX - size.width / 2, y: screen.maxY - style.topGap - size.height, width: size.width, height: size.height)
    }

    @MainActor static func input(_ m: AppModel) -> LayoutInput {
        let item = m.view == .card ? m.cardItem : nil
        var i = LayoutInput(view: m.view, title: m.activeName)
        i.preview = CardPreview(item)
        i.framed = item?.kind == .frame
        i.hidden = m.islandHidden
        return i
    }
    @MainActor static func size(_ m: AppModel, _ style: IslandStyle) -> CGSize { size(input(m), style) }

    // MARK: text measuring (AppKit, deterministic for one font)

    private static func font(_ size: CGFloat, _ weight: NSFont.Weight, mono: Bool = false) -> NSFont {
        mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    }
    static func textWidth(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, mono: Bool = false) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font(size, weight, mono: mono)]).width)
    }
    static func textHeight(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, width: CGFloat) -> CGFloat {
        let r = (s as NSString).boundingRect(with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font(size, weight)])
        return ceil(r.height)
    }
}
