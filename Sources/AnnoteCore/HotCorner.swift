import Foundation

public enum Corner: String, CaseIterable, Codable, Sendable {
    case tl, tr, bl, br
    public var title: String {
        switch self { case .tl: "Top left"; case .tr: "Top right"; case .bl: "Bottom left"; case .br: "Bottom right" }
    }
    /// `defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner`
    public var defaultsKey: String { "wvous-\(rawValue)-corner" }
}

public struct CornerStatus: Equatable, Sendable {
    public var corner: Corner
    public var macAction: String?          // nil means macOS leaves the corner free
    public var isFree: Bool { macAction == nil }
}

/// PRD 5.1. The list of corners comes from macOS, never from the app.
public enum HotCornerRule {
    /// ASSUMED except 14: on this Mac the bottom right reads 14 and System Settings shows Quick Note. The other numbers are from memory.
    /// A value that is not in this table counts as taken, because guessing "free" would take over a real macOS action.
    static let actions: [Int: String] = [2: "Mission Control", 3: "Application Windows", 4: "Desktop", 5: "Start Screen Saver",
        6: "Disable Screen Saver", 7: "Dashboard", 10: "Put Display to Sleep", 11: "Launchpad", 12: "Notification Center",
        13: "Lock Screen", 14: "Quick Note"]

    /// ASSUMED: unset, 0 and 1 mean free.
    public static func status(_ corner: Corner, value: Int?) -> CornerStatus {
        guard let v = value, v != 0, v != 1 else { return CornerStatus(corner: corner, macAction: nil) }
        return CornerStatus(corner: corner, macAction: actions[v] ?? "another action")
    }
    public static func all(_ values: [Corner: Int]) -> [CornerStatus] { Corner.allCases.map { status($0, value: values[$0]) } }
}
