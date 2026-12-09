import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// THROWAWAY. Invented content only. Mirrors the sample data in designs/prototypes/library-timeline.html.

@MainActor final class LibClipboard: Clipboard { var text: String?; var image: Data?; func readString() -> String? { text }; func readImage() -> Data? { image }; func write(_ s: String) { text = s } }
@MainActor final class LibFront: FrontApp { var bundleID: String? = nil; var name = "Notes"; var windowTitle = "Untitled" }
@MainActor final class LibCapture: ScreenCapture {
    var hasPermission = true
    func select(_ req: SelectionRequest) async -> CaptureOutcome { .cancelled }
    func requestPermission() {}
}
@MainActor final class LibKeys: HotkeyRegistrar { func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? { nil }; func unregister() {} }
@MainActor final class LibSys: SystemShortcutReader { func read() -> [SystemShortcut] { [] } }
@MainActor final class LibCorners: CornerReader { func read() -> [Corner: Int] { [:] } }
final class LibSched: Scheduler {
    var pending: [String: @MainActor () -> Void] = [:]
    @MainActor func after(_ seconds: Double, _ key: String, _ fire: @escaping @MainActor () -> Void) { pending[key] = fire }
    @MainActor func cancel(_ key: String) { pending[key] = nil }
}

struct LibSplitMix { var s: UInt64
    mutating func next() -> Double { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; z ^= z >> 31; return Double(z >> 11) / Double(1 << 53) }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() * Double(a.count)) % a.count] }
}

/// A flat picture: gradient, a few bars and a panel, like the prototype's "art" cards. Never a real screenshot.
func art(hue: Double, w: Int = 1280, h: Int = 800, dark: Bool = false) -> Data {
    // The checks run as one long synchronous stretch on the main thread, so the outer autorelease pool never drains. Without this pool,
    // each call kept its TIFF and decoded bitmap alive until the run ended (about 72 MB a call in a probe, 5 MB with the pool).
    autoreleasepool { artData(hue: hue, w: w, h: h, dark: dark) }
}

private func artData(hue: Double, w: Int, h: Int, dark: Bool) -> Data {
    let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
        let c1 = NSColor(hue: hue, saturation: 0.45, brightness: dark ? 0.28 : 0.95, alpha: 1), c2 = NSColor(hue: (hue + 0.11).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: dark ? 0.18 : 0.85, alpha: 1)
        NSGradient(starting: c1, ending: c2)?.draw(in: r, angle: -35)
        NSColor.white.withAlphaComponent(0.65).setFill()
        for (y, wd, ht) in [(0.78, 0.46, 0.06), (0.62, 0.62, 0.04), (0.54, 0.54, 0.04)] as [(Double, Double, Double)] {
            NSBezierPath(roundedRect: NSRect(x: r.width * 0.09, y: r.height * y, width: r.width * wd, height: r.height * ht), xRadius: 14, yRadius: 14).fill()
        }
        NSColor.white.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect: NSRect(x: r.width * 0.66, y: r.height * 0.08, width: r.width * 0.26, height: r.height * 0.28), xRadius: 16, yRadius: 16).fill()
        return true
    }
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    return rep.representation(using: .png, properties: [:])!
}

struct LibRig {
    let model: AppModel, vault: Vault, root: URL, defaults: UserDefaults, suite: String, clip: LibClipboard
    static let now: Date = { var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 8; c.hour = 12; return Calendar.current.date(from: c)! }()

    @MainActor init(populate: Bool = true, suite: String = "library-shots-\(UUID().uuidString)") {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-lib-\(UUID().uuidString)")
        self.suite = suite; defaults = UserDefaults(suiteName: suite)!
        clip = LibClipboard()
        let v = Vault(root: root); vault = v; v.trasher = Vault.removing
        model = AppModel(vault: v, clipboard: clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: defaults)
        model.now = { LibRig.now }
        model.start()
        if populate { try? Self.fill(v) }
        model.reload()
    }
    func cleanup() { try? FileManager.default.removeItem(at: root); UserDefaults().removePersistentDomain(forName: suite) }

    static let subjects = ["Home screen", "Checkout", "Onboarding", "Settings", "Search results", "Profile", "Empty state", "Error toast", "Nav bar", "Pricing page"]
    static let variants = ["v2", "dark", "mobile", "loading", "step 2", "compact"]
    static let reasons = ["Cut the extra step. People stalled there in the crit.", "Moved the main action closer to the thumb.", "Kept the grey. Colour pulled focus from the content.", "Bigger text. Two people missed the label.", "Matches what we shipped last month.", "Tested with three people. Two preferred this one.", "Removed the icon. The label says it already.", "Tighter spacing so the list fits on one screen.", "Rejected the carousel. Too slow to scan.", "Aligned to the 8 point grid.", "Kept the old name until the team agrees.", "This version reads better in the deck.", "Contrast failed on the first try. Fixed here.", "Simplest version that still answers the question."]
    static let notes = [("Cut onboarding to three steps", "People stalled on step four in the crit."), ("Keep the grey nav", "A brighter nav pulled attention from the content."), ("Ship search without filters", "Filters need their own round of work."), ("Use plain words on buttons", "\"Save\" tested better than \"Capture\"."), ("Drop the tour", "Nobody finished it in testing."), ("One accent colour only", "Two accents made the page feel busy."), ("Show prices up front", "Hiding them cost trust in the interviews."), ("Keep the sidebar open", "Closing it hid the project switch.")]
    static let quotes = ["People read the first two words of each line, then skim.", "A short label beats a clever one in every test we ran.", "Users forgive a slow screen sooner than a confusing one.", "Show the next step, not the whole map.", "Consistency lets people stop thinking about the interface."]
    static let topics = ["reading patterns", "labels", "loading", "navigation", "forms", "trust"]
    static let branches = ["feat/onboarding", "feat/checkout", "fix/nav-focus", "feat/search"]
    static let files = ["Sources/App/Onboarding.swift", "Sources/App/Checkout.swift", "Sources/Views/NavBar.swift", "Sources/Views/Search.swift", "Tests/OnboardingTests.swift"]
    static let apps = [("Preview", "Mockups.pdf"), ("Safari", "Pricing study"), ("Notes", "Crit notes"), ("Keynote", "Review deck")]

    struct Spec { var project: String, kind: Kind, created: Date, title: String, note: String, props: Props, hue: Double }

    /// Items for each project, sorted by time so item numbers rise with time and are unique across projects.
    static func specs(project: String, seed: UInt64, from: Date, to: Date, density: Double, kinds: [Kind]? = nil) -> [Spec] {
        var r = LibSplitMix(s: seed), out: [Spec] = [], cal = Calendar.current
        var d = from
        while d <= to {
            let wd = cal.component(.weekday, from: d), weekend = wd == 1 || wd == 7
            if r.next() <= (weekend ? density * 0.3 : density) {
                let count = 1 + Int(r.next() * r.next() * 5)
                for _ in 0..<count {
                    let x = r.next()
                    let kind = kinds.map { r.pick($0) } ?? (x < 0.3 ? .frame : x < 0.5 ? .note : x < 0.7 ? .image : x < 0.85 ? .text : .build)
                    let note = r.next() < 0.2 ? "" : r.pick(reasons), subject = r.pick(subjects)
                    let t = cal.date(bySettingHour: 9 + Int(r.next() * 9), minute: Int(r.next() * 60), second: 0, of: d)!
                    var s = Spec(project: project, kind: kind, created: t, title: "", note: note, props: Props(), hue: r.next())
                    switch kind {
                    case .frame: s.title = "\(subject), \(r.pick(variants))"; s.props = Props(link: "https://www.figma.com/design/AbCdEf\(Int(r.next() * 900 + 100))/\(project.replacingOccurrences(of: " ", with: "-"))-UI?node-id=\(Int(r.next() * 90 + 1))-3", file: "\(project) UI")
                    case .image: let (a, w) = r.pick(apps); s.title = "Screenshot, \(subject)"; s.props = Props(app: a, window: w, size: "1440 x 900")
                    case .text: s.title = "Notes on \(r.pick(topics))"; s.props = Props(site: "example.com", quote: r.pick(quotes))
                    case .build: let b = r.pick(branches); s.title = "Build \(b)"; s.props = Props(repo: project.lowercased().replacingOccurrences(of: " ", with: "-") + "-app", branch: b, files: [r.pick(files), r.pick(files)])
                    case .note: let (t, w) = r.pick(notes); s.title = t; s.note = w
                    }
                    out.append(s)
                }
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    @MainActor static func fill(_ v: Vault) throws {
        let cal = Calendar.current
        func day(_ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))! }
        _ = try? v.createProject("Harbor"); _ = try? v.createProject("Field notes"); _ = try? v.createProject("Studio")
        try v.reload()
        let pid = { (n: String) in v.projects.first { $0.name == n }!.id }
        let all = specs(project: "Harbor", seed: 7, from: day(10, 1), to: day(12, 8), density: 0.75)
            + specs(project: "Field notes", seed: 3, from: day(11, 9), to: day(11, 13), density: 0.9, kinds: [.note, .text])
        for s in all.sorted(by: { $0.created < $1.created }) {
            let img: Data? = (s.kind == .frame || s.kind == .image) ? art(hue: s.hue, w: 960, h: 600, dark: s.kind == .image && s.hue > 0.6) : nil
            try v.add(kind: s.kind, title: s.title, props: s.props, image: img, note: s.note, project: pid(s.project), created: s.created)
        }
    }
}
