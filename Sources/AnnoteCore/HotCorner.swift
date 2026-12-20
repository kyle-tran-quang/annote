import CAnnoteCore
import Foundation

public enum Corner: String, CaseIterable, Codable, Sendable {
    case tl, tr, bl, br
    /// The index the Rust rules use: 0 top left, 1 top right, 2 bottom left, 3 bottom right.
    var index: Int32 {
        switch self { case .tl: 0; case .tr: 1; case .bl: 2; case .br: 3 }
    }
    public var title: String { RustBridge.takeStringOrEmpty(annote_hot_corner_title(index)) }
    /// `defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner`
    public var defaultsKey: String { "wvous-\(rawValue)-corner" }
}

public struct CornerStatus: Equatable, Sendable {
    public var corner: Corner
    public var macAction: String?          // nil means macOS leaves the corner free
    public var isFree: Bool { macAction == nil }
}

/// PRD 5.1. The list of corners comes from macOS, never from the app. The `com.apple.dock` value is read in Swift,
/// and what it means (`annote_core::hot_corner`) is decided in Rust.
public enum HotCornerRule {
    /// ASSUMED: unset, 0 and 1 mean free. A value that is not in the table counts as taken, because guessing "free" would take over a real macOS action.
    public static func status(_ corner: Corner, value: Int?) -> CornerStatus {
        let action = RustBridge.takeString(annote_hot_corner_action(corner.index, value != nil, Int64(value ?? 0)))
        return CornerStatus(corner: corner, macAction: action)
    }
    public static func all(_ values: [Corner: Int]) -> [CornerStatus] { Corner.allCases.map { status($0, value: values[$0]) } }
}
