import Foundation
import AnnoteCore

// Pure logic for the Library timeline (PRD 5.8). No AppKit and no SwiftUI, so AnnoteChecks can run it on synthetic items.
// Ported from designs/prototypes/library-timeline.html (`groups`, `groupKey`, `short`).

public enum LibraryGroupBy: Sendable { case day, week, month }

/// The four zoom stops. One control, four stops (PRD 5.8).
public enum ZoomStop: Int, CaseIterable, Sendable {
    case closeUp = 1, medium, small, bigPicture

    public var by: LibraryGroupBy {
        switch self { case .closeUp, .medium: .day; case .small: .week; case .bigPicture: .month }
    }
    public var name: String {
        switch self {
        case .closeUp: Words.Library.closeUp
        case .medium: Words.Library.medium
        case .small: Words.Library.small
        case .bigPicture: Words.Library.bigPicture
        }
    }
    /// What VoiceOver says. The groups are never drawn as words, only spoken.
    public var spoken: String {
        let g = switch by { case .day: Words.Library.byDay; case .week: Words.Library.byWeek; case .month: Words.Library.byMonth }
        return "\(name), \(g)"
    }
    /// One step bigger picture is +1, one step closer is -1. Stops at both ends.
    public func moved(by steps: Int) -> ZoomStop { ZoomStop(rawValue: min(4, max(1, rawValue + steps))) ?? self }
    /// Where the stop sits on the bar, 0 to 1.
    public var fraction: Double { Double(rawValue - 1) / 3 }
    public static func nearest(toFraction f: Double) -> ZoomStop { ZoomStop(rawValue: Int((min(1, max(0, f)) * 3).rounded()) + 1) ?? .closeUp }
    /// From a stored number. Anything outside 1 to 4 means Close-up.
    public static func stored(_ n: Int) -> ZoomStop { ZoomStop(rawValue: n) ?? .closeUp }
}

public struct LibraryGroup: Identifiable, Equatable, Sendable {
    public let key: String          // "2026-12-08", "2026-W49" or "2026-12". Sorts the same as time.
    public let label: String        // "Dec 8", "Week 49", "December"
    public let heading: String      // a day: its newest item's title. A week or month: the date range.
    public let items: [Item]        // newest first
    public var id: String { key }
}

public struct LibraryGrouping: Sendable {
    public var now: Date
    public var calendar: Calendar
    public init(now: Date = Date(), calendar: Calendar = .current) { self.now = now; self.calendar = calendar }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private var iso: Calendar { var c = Calendar(identifier: .iso8601); c.timeZone = calendar.timeZone; return c }

    /// "Dec 8", or "Dec 8, 2025" when the year is not this year.
    public func shortDate(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        let m = Self.months[max(0, min(11, (c.month ?? 1) - 1))].prefix(3)
        let sameYear = c.year == calendar.component(.year, from: now)
        return "\(m) \(c.day ?? 1)" + (sameYear ? "" : ", \(c.year ?? 0)")
    }

    /// When an item was saved, "Jun 12, 23:45": the day as `shortDate` writes it, then the time on a 24 hour clock, in this calendar's time zone.
    /// It stands in for the note on a card whose item has none (owner, 2026-12-08). A capture from another year reads "Jun 12, 2025, 23:45".
    public func captureStamp(_ d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return shortDate(d) + String(format: ", %02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    public func key(_ d: Date, by: LibraryGroupBy) -> String {
        switch by {
        case .day: let c = calendar.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        case .month: let c = calendar.dateComponents([.year, .month], from: d); return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        case .week: let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d); return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
        }
    }

    private func label(_ d: Date, by: LibraryGroupBy) -> String {
        switch by {
        case .day: return shortDate(d)
        case .week: return "\(Words.week) \(iso.component(.weekOfYear, from: d))"
        case .month:
            let c = calendar.dateComponents([.year, .month], from: d)
            return Self.months[max(0, min(11, (c.month ?? 1) - 1))] + (c.year == calendar.component(.year, from: now) ? "" : " \(c.year ?? 0)")
        }
    }

    /// Every item lands in exactly one group, so counts add up at every stop and no item is drawn twice.
    /// Newest group first, newest item first. Timeline name and image name are separate: a day defaults to its date,
    /// or a custom timeline heading if set, and does not depend on item titles.
    public func groups(_ items: [Item], by: LibraryGroupBy, headings: [String: String] = [:]) -> [LibraryGroup] {
        var order: [String] = [], lists: [String: [Item]] = [:]
        for it in items.sorted(by: { ($0.created, $0.id) > ($1.created, $1.id) }) {
            let k = key(it.created, by: by)
            if lists[k] == nil { order.append(k) }
            lists[k, default: []].append(it)
        }
        return order.compactMap { k in
            guard let list = lists[k], let newest = list.first, let oldest = list.last else { return nil }
            let heading: String
            if let custom = headings[k], !custom.isEmpty {
                heading = custom
            } else if by == .day {
                heading = shortDate(newest.created)
            } else if self.key(oldest.created, by: .day) == self.key(newest.created, by: .day) {
                heading = shortDate(newest.created)
            } else {
                heading = Words.Library.dateRange(shortDate(oldest.created), shortDate(newest.created))
            }
            return LibraryGroup(key: k, label: label(newest.created, by: by), heading: heading, items: list)
        }
    }

    /// An item with no title (it should not happen) is named by its kind, so a heading is never blank.
    public static func title(_ i: Item) -> String {
        let t = i.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? i.kind.rawValue : t
    }

    // MARK: search

    /// Every word of the query has to be found somewhere in the note, the title or the props text. Case and accents are ignored.
    public static func matches(_ i: Item, query: String) -> Bool {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if terms.isEmpty { return true }
        let p = i.props
        let hay = ([i.note, i.title, p.link, p.file, p.repo, p.branch, p.site, p.quote, p.app, p.window, p.size, p.dropped].compactMap { $0 } + (p.files ?? []))
            .joined(separator: "\n")
        return terms.allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
    public static func filter(_ items: [Item], query: String) -> [Item] { items.filter { matches($0, query: query) } }
}

// MARK: layout

/// How many cards sit in a row at each stop, from the width the cards have. Pure, so it can be checked.
public enum LibraryLayout {
    public static let gap: [ZoomStop: CGFloat] = [.closeUp: 20, .medium: 14, .small: 10, .bigPicture: 6]
    /// Fixed cell widths at the three smaller stops. Close-up cells share the width instead.
    public static func cellWidth(_ s: ZoomStop) -> CGFloat? {
        switch s { case .closeUp: nil; case .medium: 150; case .small: 100; case .bigPicture: 60 }
    }
    public static func columns(_ s: ZoomStop, width: CGFloat) -> Int {
        let g = gap[s] ?? 10
        guard let c = cellWidth(s) else { return width >= 2 * 200 + g ? 2 : 1 }
        return max(1, Int(((width + g) / (c + g)).rounded(.down)))
    }
    public static func width(of s: ZoomStop, columns: Int, available: CGFloat) -> CGFloat {
        if let c = cellWidth(s) { return c }
        let g = gap[s] ?? 10
        return max(60, (available - g * CGFloat(columns - 1)) / CGFloat(columns))
    }
    /// The longest side, in pixels, to decode for a card at this stop (twice the width, for a Retina screen).
    public static func pixels(_ s: ZoomStop) -> Int {
        switch s { case .closeUp: 720; case .medium: 320; case .small: 224; case .bigPicture: 128 }
    }

    /// One row of the timeline. A group's first row carries its date, count, dot and heading. The rest carry cards only.
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let group: LibraryGroup
        public let items: [Item]
        public let isFirst: Bool
        public let isTop: Bool        // first row of the whole timeline
        public let isLast: Bool       // last row of the whole timeline
        public var firstItemID: Int { items[0].id }
    }
    public static func rows(_ groups: [LibraryGroup], columns: Int) -> [Row] {
        var out: [Row] = []
        let cols = max(1, columns)
        for (gi, g) in groups.enumerated() {
            var i = 0, n = 0
            while i < g.items.count {
                let chunk = Array(g.items[i..<min(g.items.count, i + cols)])
                out.append(Row(id: "\(g.key)#\(n)", group: g, items: chunk, isFirst: n == 0, isTop: gi == 0 && n == 0, isLast: gi == groups.count - 1 && i + cols >= g.items.count))
                i += cols; n += 1
            }
        }
        return out
    }
}
