#if DEBUG
import SwiftUI
import AppKit
import AnnoteCore

/// DEBUG tooling. Renders every island state offscreen to a PNG so the layout can be looked at without a window server.
/// To run it, a throwaway executable target needs only this (it is not part of the app):
///     let written = try await PreviewRender.renderAll(to: URL(fileURLWithPath: "/tmp/annote-shots/island"))
/// The model is built on local fakes (copied here on purpose: the island must not import AnnoteChecks).
///
/// ImageRenderer cannot draw AppKit-backed controls (TextField, Menu). They show as yellow boxes. So the views draw a stand-in with the
/// same metrics when `\.isRendering` is true. The real controls are used in the app.
@MainActor
public enum PreviewRender {
    // MARK: fakes

    @MainActor final class Clip: Clipboard { var text: String?; func readString() -> String? { text }; func write(_ s: String) { text = s } }
    @MainActor final class Front: FrontApp { var bundleID: String? = "com.apple.Notes"; var name = "Notes"; var windowTitle = "Untitled" }
    @MainActor final class Cap: ScreenCapture {
        var hasPermission = true; var outcome: CaptureOutcome = .cancelled; var hold = false
        func select(_ req: SelectionRequest) async -> CaptureOutcome {
            if hold { try? await Task.sleep(nanoseconds: 120_000_000_000) }      // the area is never chosen: the model stays in .selecting
            return outcome
        }
        func requestPermission() {}
    }
    @MainActor final class Keys: HotkeyRegistrar {
        var refuse: HotkeyProblem?
        func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? { refuse }
        func unregister() {}
    }
    @MainActor final class Sys: SystemShortcutReader { func read() -> [SystemShortcut] { [] } }
    @MainActor final class Corners: CornerReader { var values: [Corner: Int] = [:]; func read() -> [Corner: Int] { values } }
    /// Never fires: a rendered state stays where it was put.
    final class Still: Scheduler {
        @MainActor func after(_ seconds: Double, _ key: String, _ fire: @escaping @MainActor () -> Void) {}
        @MainActor func cancel(_ key: String) {}
    }

    @MainActor struct Rig {
        let model: AppModel, clip = Clip(), front = Front(), cap = Cap(), keys = Keys(), corners = Corners(), root: URL
        init(refuseHotkey: HotkeyProblem? = nil) {
            root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-island-shots-\(UUID().uuidString)")
            keys.refuse = refuseHotkey
            let v = Vault(root: root); v.trasher = Vault.removing
            let defaults = UserDefaults(suiteName: "annote-island-shots-\(UUID().uuidString)")!
            model = AppModel(vault: v, clipboard: clip, front: front, capture: cap, hotkeys: keys, systemShortcuts: Sys(), corners: corners, scheduler: Still(), defaults: defaults)
            model.start()
        }
        func cleanup() { try? FileManager.default.removeItem(at: root) }
        func settle() async { for _ in 0..<30 { await Task.yield() } }
    }

    // MARK: sample content (invented, never the owner's work)

    /// A pretend app window, drawn with Core Graphics, so the card has a picture to preview.
    static func mockScreenshot(width: Int = 1280, height: Int = 800, tint: NSColor = NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1)) -> Data {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Data() }
        func fill(_ c: NSColor, _ r: CGRect, radius: CGFloat = 0) {
            ctx.setFillColor(c.cgColor)
            if radius > 0 { ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.fillPath() } else { ctx.fill(r) }
        }
        let W = CGFloat(width), H = CGFloat(height)
        fill(tint, CGRect(x: 0, y: 0, width: W, height: H))
        fill(NSColor(white: 0.90, alpha: 1), CGRect(x: 0, y: H - 56, width: W, height: 56))
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() { fill(c, CGRect(x: 22 + CGFloat(i) * 26, y: H - 36, width: 16, height: 16), radius: 8) }
        fill(NSColor(white: 0.93, alpha: 1), CGRect(x: 0, y: 0, width: 260, height: H - 56))
        for i in 0..<7 { fill(NSColor(white: i == 1 ? 0.80 : 0.86, alpha: 1), CGRect(x: 20, y: H - 110 - CGFloat(i) * 52, width: 200, height: 34), radius: 8) }
        fill(NSColor(red: 0.20, green: 0.38, blue: 0.95, alpha: 1), CGRect(x: 320, y: H - 220, width: 360, height: 120), radius: 18)
        fill(NSColor(white: 0.82, alpha: 1), CGRect(x: 320, y: H - 330, width: 640, height: 22), radius: 8)
        fill(NSColor(white: 0.86, alpha: 1), CGRect(x: 320, y: H - 372, width: 520, height: 22), radius: 8)
        for i in 0..<3 { fill(NSColor(white: 0.97, alpha: 1), CGRect(x: 320 + CGFloat(i) * 300, y: 80, width: 270, height: 230), radius: 16) }
        guard let cg = ctx.makeImage() else { return Data() }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) ?? Data()
    }

    static let figmaURL = "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding-flow?node-id=1-3&t=junk"

    static func cal(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: 14)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Friday 11 December 2026 is "now". The week is ISO week 50.
    static let now = cal(2026, 12, 11, 15)

    /// Fills the active project with a believable week. Returns nothing: the model reads it back.
    static func seed(_ r: Rig) throws {
        let v = r.model.vault
        r.model.newProject("Harbor")          // makes it and sets it active
        r.model.now = { now }
        let png = mockScreenshot()
        func add(_ k: Kind, _ title: String, _ note: String, _ props: Props, _ when: Date, image: Bool = false) throws {
            _ = try v.add(kind: k, title: title, props: props, image: image ? png : nil, note: note, project: "harbor", created: when)
        }
        try add(.image, "Screenshot of Notes", "Dropped the second tab: nobody opened it in the test", Props(app: "Notes", window: "Untitled", size: "640 x 420"), cal(2026, 12, 7, 9), image: true)
        try add(.frame, "Onboarding flow", "Single page beats three steps", Props(link: figmaURL, file: "Onboarding flow"), cal(2026, 12, 8, 11), image: true)
        try add(.build, "harbor-web", "Shipped the single page signup behind a flag", Props(repo: "harbor-web", branch: "single-page", files: ["Signup.swift", "Flow.swift"]), cal(2026, 12, 9, 16))
        try add(.image, "Screenshot of Safari", "", Props(app: "Safari", window: "Competitor pricing", size: "1024 x 640"), cal(2026, 12, 10, 12), image: true)
        try add(.note, "Keep the grey nav until the next round of tests", "Keep the grey nav until the next round of tests", Props(), cal(2026, 12, 11, 9))
        try add(.text, "Guest mode converts better", "Guest checkout is the pattern to copy", Props(site: "example.com", quote: "Guest mode converts better."), cal(2026, 12, 11, 14))
        try add(.image, "Screenshot of Figma", "", Props(app: "Figma", window: "Onboarding", size: "1280 x 800"), cal(2026, 12, 11, 14), image: true)
        // one item last week, so "Last week" is live
        try add(.note, "Moved the project list into the title", "Moved the project list into the title", Props(), cal(2026, 12, 3, 10))
        r.model.reload()
    }

    // MARK: render

    struct Backdrop<Content: View>: View {
        let style: IslandStyle
        let width: CGFloat, height: CGFloat
        let content: Content
        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.34), Color(red: 0.36, green: 0.27, blue: 0.40), Color(red: 0.55, green: 0.38, blue: 0.36)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // a window behind the island, so a light surface under it shows the edge
                RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.96)).frame(width: width - 120, height: height).offset(y: 150)
                // menu bar
                HStack(spacing: 14) {
                    Text("Figma").bold(); Text("File"); Text("Edit"); Text("View")
                    Spacer(); Text("Fri 11 Dec  3:14 PM")
                }
                .font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.9)).padding(.horizontal, 14)
                .frame(width: width, height: style.isNotch ? 32 : 24)
                .background(Color.black.opacity(0.28))
                content.frame(width: width, alignment: .top)
            }
            .frame(width: width, height: height, alignment: .top)
            .clipped()
        }
    }

    static func image(_ rig: Rig, style: IslandStyle, mic: MicState = .idle) -> NSImage? {
        let env = IslandEnvironment(); env.style = style; env.micState = mic
        env.panelMic = PanelMic(model: rig.model)
        let input = IslandLayout.input(rig.model)
        let size = IslandLayout.size(input, style)
        let width: CGFloat = 640
        let height = max(150, size.height + style.topGap + 36)
        let root = IslandRootView(model: rig.model, env: env)
            .environment(\.isRendering, true)
            .padding(.top, style.topGap)
        let view = Backdrop(style: style, width: width, height: height, content: root).environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.nsImage
    }

    static func write(_ img: NSImage?, to url: URL) throws {
        guard let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }

    static let notchStyle = IslandStyle(presentation: .notch, notchSize: IslandMetrics.fallbackNotch)
    static let islandStyle = IslandStyle(presentation: .island, notchSize: IslandMetrics.fallbackNotch)

    /// A scene is a name and the steps that put a fresh model in that state.
    struct Scene {
        let name: String; var mic: MicState = .idle; let setup: (Rig) async throws -> Void
        init(name: String, mic: MicState = .idle, setup: @escaping (Rig) async throws -> Void) { self.name = name; self.mic = mic; self.setup = setup }
    }

    static var scenes: [Scene] {
        let long = "Moved the button above the fold so the call to action is visible without scrolling on a laptop"
        return [
            Scene(name: "01-collapsed") { _ in },
            Scene(name: "02-peek") { r in r.model.pointerEntered() },
            Scene(name: "03-selecting") { r in
                r.cap.hold = true
                r.model.hotkeyPressed(); await Task.yield()
            },
            Scene(name: "04-card-empty-image") { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle()
            },
            Scene(name: "05-card-typing-frame") { r in
                r.front.bundleID = "com.figma.Desktop"; r.front.name = "Figma"; r.clip.text = figmaURL
                r.cap.outcome = .saved(Shot(png: mockScreenshot(width: 900, height: 1100), app: "Figma", window: "Onboarding", size: "900 x 1100"))
                r.model.hotkeyPressed(); await r.settle()
                r.model.draft = long
            },
            Scene(name: "04b-card-text-quote") { r in
                if let t = r.model.items.first(where: { $0.kind == .text }) { r.model.openCard(t.id, keyboard: true) }
            },
            Scene(name: "04c-card-build-files") { r in
                if let b = r.model.items.first(where: { $0.kind == .build }) { r.model.openCard(b.id, keyboard: true); r.model.draft = "Shipped" }
            },
            Scene(name: "04d-card-note-no-preview") { r in
                if let n = r.model.items.first(where: { $0.kind == .note }) { r.model.openCard(n.id, keyboard: true) }
            },
            Scene(name: "04e-card-long-project-name") { r in
                r.model.newProject("Q4 onboarding redesign for the partner portal and the billing flow")
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle()
            },
            Scene(name: "04f-card-mic-listening", mic: .listening) { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle()
            },
            Scene(name: "04g-card-mic-denied", mic: .denied) { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle()
            },
            Scene(name: "02b-peek-figma") { r in r.front.bundleID = "com.figma.Desktop"; r.front.name = "Figma"; r.model.pointerEntered() },
            Scene(name: "06-card-corner") { r in
                r.model.secondsSinceKey = { 0.4 }
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.cornerFired(); await r.settle()
            },
            Scene(name: "07-panel-timeline") { r in r.model.openPanel(.timeline) },
            Scene(name: "07b-panel-long-project-name") { r in
                r.model.newProject("Q4 onboarding redesign for the partner portal and the billing flow"); r.model.openPanel(.timeline)
            },
            Scene(name: "07c-panel-editing-row") { r in
                r.model.openPanel(.timeline)
                if let i = r.model.items.first(where: { !$0.hasNote }) { r.model.startEdit(i.id); r.model.editDraft = "Competitors hide the price" }
            },
            Scene(name: "08-panel-summary") { r in r.model.openPanel(.summary) },
            Scene(name: "09-panel-summary-last-week") { r in r.model.openPanel(.summary); r.model.weekOffset = -1 },
            Scene(name: "10-error-screen-off") { r in r.cap.hasPermission = false; r.model.hotkeyPressed(); await r.settle() },
            Scene(name: "11-error-capture-failed") { r in r.cap.outcome = .failed; r.model.hotkeyPressed(); await r.settle() },
            Scene(name: "12-error-save-failed") { r in r.model.setPaused(true); r.model.hotkeyPressed(); await r.settle() },
            Scene(name: "13-error-corner-taken") { r in
                r.model.setCorner(.bl); r.corners.values[.bl] = 2; r.model.refreshSystem()
            },
            Scene(name: "14-confirm-copied") { r in
                if let i = r.model.items.first { r.model.copy(i) }
            },
            Scene(name: "16-confirm-saved") { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle(); r.model.draft = "Because the grey read better"; r.model.closeCard(.save)
            },
            Scene(name: "17-card-image-copied") { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle(); r.model.copyCardImage()
            },
            Scene(name: "15-confirm-saved-copied") { r in
                r.cap.outcome = .saved(Shot(png: mockScreenshot(), app: "Notes", window: "Untitled", size: "1280 x 800"))
                r.model.hotkeyPressed(); await r.settle(); r.model.draft = "Because the grey read better"; r.model.saveAndCopyCard()
            },
        ]
    }

    /// Renders every scene in both presentations to `dir`. Returns the file names written.
    public static func renderAll(to dir: URL) async throws -> [String] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var written: [String] = []
        for scene in scenes {
            for (tag, style) in [("notch", notchStyle), ("island", islandStyle)] {
                let rig = Rig(); defer { rig.cleanup() }
                try seed(rig)
                try await scene.setup(rig)
                let name = "\(tag)-\(scene.name).png"
                try write(image(rig, style: style, mic: scene.mic), to: dir.appendingPathComponent(name))
                written.append(name)
            }
        }
        return written
    }
}
#endif
