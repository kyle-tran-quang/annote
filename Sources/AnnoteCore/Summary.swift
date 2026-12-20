import CAnnoteCore
import Foundation

public struct WeekID: Equatable, Hashable, Sendable {
    public var year: Int, week: Int
    public init(year: Int, week: Int) { self.year = year; self.week = week }
    public static var cal: Calendar { var c = Calendar(identifier: .iso8601); c.timeZone = .current; return c }
    public init(_ d: Date) {
        let localSecs = Int64(d.timeIntervalSince1970) + Int64(TimeZone.current.secondsFromGMT(for: d))
        let w = annote_summary_week_from_secs(localSecs)
        self.year = Int(w.year)
        self.week = Int(w.week)
    }
    public var label: String {
        RustBridge.takeStringOrEmpty(annote_summary_week_label(Int64(year), UInt32(max(0, week))))
    }
    public var file: String {
        RustBridge.takeStringOrEmpty(annote_summary_week_file(Int64(year), UInt32(max(0, week))))
    }
    public func shifted(_ weeks: Int) -> WeekID {
        let w = annote_summary_week_shifted(Int64(year), UInt32(max(0, week)), Int64(weeks))
        return WeekID(year: Int(w.year), week: Int(w.week))
    }
}

private struct DigestDTO: Codable {
    var shipped: [ItemDTO]
    var decided: [ItemDTO]
    var noNote: [ItemDTO]
}

/// PRD 5.7. Shipped, Decided, No note. Each line cites item numbers. The text is the user's own note, so the
/// Summary never states a decision the user did not record.
public struct Digest: Equatable, Sendable {
    public var shipped: [Item], decided: [Item], noNote: [Item]
    public init(_ items: [Item]) {
        let itemsJson = FFIJSON.encode(items.map(ItemDTO.init))
        let json = itemsJson.withCString { RustBridge.takeStringOrEmpty(annote_summary_digest_json($0)) }
        if let dto = FFIJSON.decode(DigestDTO.self, from: json) {
            shipped = dto.shipped.map { $0.toItem() }
            decided = dto.decided.map { $0.toItem() }
            noNote = dto.noNote.map { $0.toItem() }
        } else {
            shipped = []; decided = []; noNote = []
        }
    }
    public var isEmpty: Bool { shipped.isEmpty && decided.isEmpty && noNote.isEmpty }
    public static func cite(_ l: [Item]) -> String {
        let itemsJson = FFIJSON.encode(l.map(ItemDTO.init))
        return itemsJson.withCString { RustBridge.takeStringOrEmpty(annote_summary_cite($0)) }
    }

    public func markdown(week: WeekID, project: String) -> String {
        let sJson = FFIJSON.encode(shipped.map(ItemDTO.init))
        let dJson = FFIJSON.encode(decided.map(ItemDTO.init))
        let nJson = FFIJSON.encode(noNote.map(ItemDTO.init))
        return sJson.withCString { sC in
            dJson.withCString { dC in
                nJson.withCString { nC in
                    project.withCString { pC in
                        RustBridge.takeStringOrEmpty(
                            annote_summary_markdown(sC, dC, nC, Int64(week.year), UInt32(max(0, week.week)), pC)
                        )
                    }
                }
            }
        }
    }
}
