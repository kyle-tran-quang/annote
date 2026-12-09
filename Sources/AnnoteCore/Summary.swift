import Foundation

public struct WeekID: Equatable, Hashable, Sendable {
    public var year: Int, week: Int
    public init(year: Int, week: Int) { self.year = year; self.week = week }
    public static var cal: Calendar { var c = Calendar(identifier: .iso8601); c.timeZone = .current; return c }
    public init(_ d: Date) { let c = WeekID.cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d); year = c.yearForWeekOfYear!; week = c.weekOfYear! }
    public var label: String { "Week \(week)" }
    public var file: String { String(format: "%04d-W%02d", year, week) }
    public func shifted(_ weeks: Int) -> WeekID {
        let start = WeekID.cal.date(from: DateComponents(weekday: 2, weekOfYear: week, yearForWeekOfYear: year))!
        return WeekID(WeekID.cal.date(byAdding: .weekOfYear, value: weeks, to: start)!)
    }
}

/// PRD 5.7. Shipped, Decided, No note. Each line cites item numbers. The text is the user's own note, so the
/// Summary never states a decision the user did not record.
public struct Digest: Equatable, Sendable {
    public var shipped: [Item], decided: [Item], noNote: [Item]
    public init(_ items: [Item]) {
        let sorted = items.sorted { $0.id < $1.id }
        shipped = sorted.filter { $0.hasNote && $0.kind == .build }
        decided = sorted.filter { $0.hasNote && $0.kind != .build }
        noNote = sorted.filter { !$0.hasNote }
    }
    public var isEmpty: Bool { shipped.isEmpty && decided.isEmpty && noNote.isEmpty }
    public static func cite(_ l: [Item]) -> String { l.map { "#\($0.id)" }.joined(separator: ", ") }

    public func markdown(week: WeekID, project: String) -> String {
        func sec(_ h: String, _ l: [Item]) -> String {
            l.isEmpty ? "" : "**\(h)**\n" + l.map { "- \(Comment.oneLine($0.note, Comment.noteMax)) (#\($0.id)\($0.props.link.map { ", " + $0 } ?? ""))" }.joined(separator: "\n") + "\n\n"
        }
        return "\(week.label), \(project)\n\n" + sec(Words.shipped, shipped) + sec(Words.decided, decided)
            + (noNote.isEmpty ? "" : Words.noNoteList(Digest.cite(noNote)) + "\n")
    }
}
