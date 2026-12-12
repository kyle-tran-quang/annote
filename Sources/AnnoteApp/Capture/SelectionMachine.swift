import CoreGraphics
import AnnoteCore

public enum SelectionChoice: Equatable, Sendable {
    case window(WindowInfo)
    case area(CGRect)          // Quartz points, inside one display
    case nothing               // Esc, a click on nothing, or a drag too small to mean anything
}

/// The rules of PRD 5.3 with no AppKit, so they run against a fixture. Every point and rect is Quartz (top left origin, points).
/// Hover outlines the window under the pointer. A press that moves 4 points or more is a drag, and the box ignores window
/// edges. A press that does not move chooses the window that was outlined when the button went down.
public struct SelectionMachine {
    public private(set) var windows: [WindowInfo]
    public private(set) var hover: WindowInfo?
    public private(set) var dragRect: CGRect?
    public let ownPID: Int32
    /// The selection's own overlay windows. They sit above everything and are never a choice.
    public var ignoredIDs: Set<UInt32> = []
    /// The smallest side a dragged box may have. Smaller means the user did not mean it, and nothing is saved.
    public static let minimumSide: CGFloat = 4

    private var displays: [CGRect]
    private var pointer: CGPoint?
    private var press: (start: CGPoint, window: WindowInfo?, confine: CGRect)?
    private var dragging = false

    public init(windows: [WindowInfo], ownPID: Int32, displays: [CGRect]) {
        self.windows = windows; self.ownPID = ownPID; self.displays = displays
    }

    public var isPressed: Bool { press != nil }

    /// The person left (another app, another Space) with a button down, or the displays changed under a drag. The press is dropped so
    /// the 0.25 s refresh runs again and hover follows the new windows. Hover itself stays until the next refresh.
    public mutating func cancelPress() { press = nil; dragging = false; dragRect = nil }

    /// A display was added, removed or moved. Later drags are confined to the new set.
    public mutating func setDisplays(_ d: [CGRect]) { displays = d }

    /// The 0.25 s timer: a fresh window list and the pointer as it is now. Ignored while a button is down, so the choice
    /// made at the press cannot change under the user's hand.
    public mutating func refresh(windows: [WindowInfo], pointer: CGPoint?) {
        self.windows = windows
        guard press == nil else { return }
        if let pointer { self.pointer = pointer }
        hover = self.pointer.flatMap(window(at:))
    }

    public mutating func move(to p: CGPoint) {
        pointer = p
        guard press == nil else { return }
        hover = window(at: p)
    }

    public mutating func press(at p: CGPoint) {
        pointer = p
        let confine = displays.first { $0.insetBy(dx: -1, dy: -1).contains(p) } ?? displays.reduce(CGRect.null) { $0.union($1) }
        press = (p, window(at: p), confine)
        dragging = false; dragRect = nil
    }

    public mutating func drag(to p: CGPoint) {
        guard let press else { return }
        let q = Self.clamp(p, to: press.confine)
        pointer = q
        if !dragging {
            guard WindowSnap.isDrag(from: press.start, to: q) else { return }
            dragging = true
        }
        dragRect = WindowSnap.rect(from: press.start, to: q)
        hover = nil
    }

    public mutating func release(at p: CGPoint) -> SelectionChoice {
        guard let pressed = press else { return .nothing }
        press = nil
        defer { dragging = false; dragRect = nil }
        if dragging {
            let r = WindowSnap.rect(from: pressed.start, to: Self.clamp(p, to: pressed.confine))
            return r.width >= Self.minimumSide && r.height >= Self.minimumSide ? .area(r) : .nothing
        }
        return pressed.window.map { .window($0) } ?? .nothing
    }

    /// Annote's own windows are not chosen, and they are not skipped either. Skipping would outline and save a window that is
    /// hidden behind Annote's island, note card, Library or Settings. So the list is read front to back: an Annote window of any
    /// layer that holds the point ends the search with nothing, and the first normal window of another app is the choice.
    /// `WindowSnap.topWindow` holds the rules for what a normal window is.
    /// ASSUMED: a transparent part of an Annote panel also blocks. That is wrong only if a panel is much bigger than what it draws.
    func window(at p: CGPoint) -> WindowInfo? {
        for w in windows where !ignoredIDs.contains(w.id) {
            if w.pid == ownPID {
                if w.alpha > 0.05 && w.frame.width >= 20 && w.frame.height >= 20 && w.frame.contains(p) { return nil }
            } else if WindowSnap.topWindow(at: p, in: [w], excludingPID: ownPID) != nil {
                return w
            }
        }
        return nil
    }

    static func clamp(_ p: CGPoint, to r: CGRect) -> CGPoint {
        guard !r.isNull, !r.isEmpty else { return p }
        return CGPoint(x: min(max(p.x, r.minX), r.maxX), y: min(max(p.y, r.minY), r.maxY))
    }
}
