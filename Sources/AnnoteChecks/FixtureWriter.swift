import Foundation
import CoreGraphics
import AnnoteCore

// Parity fixtures (windows-port-plan.md, sub-task 2). The Swift code is the reference. `AnnoteChecks --fixtures <folder>` runs real AnnoteCore
// code over fixed inputs and writes what it answers as plain JSON and markdown. The Rust port (sub-task 3) must give the same answers.
// Nothing here reads the clock, the network, the user's vault or the user's defaults, and every input is written out in the fixture, so a
// run on any Mac gives the same bytes. Run it through `scripts/fixtures.sh`, which sets TZ=UTC (the week rules read the current zone).

/// A JSON value from a Swift value. Optional values become null.
func orNull(_ v: Any?) -> Any { v ?? NSNull() }

enum FX {
    static func d(_ v: CGFloat) -> Double { Double(v) }
    static func pt(_ p: CGPoint) -> [String: Any] { ["x": d(p.x), "y": d(p.y)] }
    static func size(_ s: CGSize) -> [String: Any] { ["w": d(s.width), "h": d(s.height)] }
    /// A rectangle as its origin and size, so a rectangle moved by a transform keeps exactly the numbers it has.
    static func rect(_ r: CGRect) -> [String: Any] { ["x": d(r.origin.x), "y": d(r.origin.y), "w": d(r.size.width), "h": d(r.size.height)] }
    static func ptIn(_ o: [String: Any]) -> CGPoint { CGPoint(x: o["x"] as! Double, y: o["y"] as! Double) }

    /// One case: a name, what goes in, what Swift says comes out.
    static func kase(_ name: String, _ input: Any, _ expected: Any) -> [String: Any] { ["name": name, "input": input, "expected": expected] }

    static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0, _ s: Int = 0) -> Date {
        utc.date(from: DateComponents(timeZone: utc.timeZone, year: y, month: m, day: d, hour: h, minute: mi, second: s))!
    }
    /// 2026-12-14T09:30:05Z. Whole seconds, because the item file keeps whole seconds.
    static func iso(_ d: Date) -> String { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f.string(from: d) }

    static func props(_ p: Props) -> [String: Any] {
        var o: [String: Any] = [:]
        if let v = p.link { o["link"] = v }
        if let v = p.file { o["file"] = v }
        if let v = p.repo { o["repo"] = v }
        if let v = p.branch { o["branch"] = v }
        if let v = p.files { o["files"] = v }
        if let v = p.site { o["site"] = v }
        if let v = p.quote { o["quote"] = v }
        if let v = p.app { o["app"] = v }
        if let v = p.window { o["window"] = v }
        if let v = p.size { o["size"] = v }
        if let v = p.dropped { o["dropped"] = v }
        return o
    }
    static func item(_ i: Item) -> [String: Any] {
        ["id": i.id, "kind": i.kind.rawValue, "title": i.title, "created": iso(i.created), "note": i.note, "props": props(i.props),
         "image": orNull(i.image), "project": i.project, "fileName": i.fileName, "starred": i.starred, "edited": orNull(i.edited)]
    }
    static func theme(_ t: LibraryTheme) -> [String: Any] { ["id": t.id, "name": t.name, "items": t.items, "isOther": t.isOther] }
    static func entry(_ e: StoryEntry) -> [String: Any] {
        switch e { case .section(let s): return ["section": s]; case .item(let n): return ["item": n] }
    }
    static func story(_ s: Story) -> [String: Any] { ["title": s.title, "entries": s.entries.map(entry)] }
    static func hotkey(_ h: Hotkey) -> [String: Any] { ["keyCode": Int(h.keyCode), "modifiers": Int(h.modifiers), "key": h.key, "doubleTap": h.doubleTap] }
    static func rgb(_ c: RGB) -> [String: Any] { ["r": c.r, "g": c.g, "b": c.b] }
}

/// Writes under one folder and removes what an earlier run wrote, so a fixture that no longer exists does not stay behind.
final class FixtureWriter {
    let root: URL
    init(root: URL) {
        self.root = root
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        // README.md is written by hand and kept. Everything else here is generated, except render/RESULTS.md (measured by the Rust test, kept).
        for u in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent != "README.md" {
            if u.lastPathComponent == "render" {
                for v in (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] where v.lastPathComponent != "RESULTS.md" { try? fm.removeItem(at: v) }
                continue
            }
            try? fm.removeItem(at: u)
        }
    }
    func json(_ path: String, _ obj: Any) {
        guard JSONSerialization.isValidJSONObject(obj) else { fatalError("fixture \(path) is not valid JSON (a NaN or an infinity, probably)") }
        let data = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        text(path, String(decoding: data, as: UTF8.self) + "\n")
    }
    func text(_ path: String, _ s: String) { bytes(path, Data(s.utf8)) }
    func bytes(_ path: String, _ data: Data) {
        let u = root.appendingPathComponent(path)
        try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! data.write(to: u, options: .atomic)
    }
}

/// `--fixtures <folder>`. Exits through the caller.
func generateFixtures(into dir: URL) {
    // The week rules and the item file names read the current time zone. The fixtures are written for UTC.
    guard TimeZone.current.secondsFromGMT() == 0 else {
        FileHandle.standardError.write(Data("Fixtures are written for UTC. Run scripts/fixtures.sh, which sets TZ=UTC.\n".utf8))
        reachedSummary = true      // not a check run: stop main.swift from reporting "CHECKS DID NOT FINISH"
        exit(2)
    }
    let w = FixtureWriter(root: dir)
    fixtureItemFiles(w)
    fixtureComment(w)
    fixtureSummary(w)
    fixtureFigmaLink(w)
    fixtureVaultRules(w)
    fixtureVaultScenario(w)
    fixtureNoteRules(w)
    fixtureHotCorner(w)
    fixtureDoubleTap(w)
    fixtureHotkey(w)
    fixtureUpdate(w)
    fixtureNudge(w)
    fixtureWords(w)
    fixtureThemes(w)
    fixtureCanvas(w)
    fixtureStory(w)
    fixturePicture(w)
    fixtureRender(w)
    fixtureGeometry(w)
    fixtureGrouping(w)
    fixtureHandoff(w)
    print("Wrote fixtures to \(dir.path)")
}
