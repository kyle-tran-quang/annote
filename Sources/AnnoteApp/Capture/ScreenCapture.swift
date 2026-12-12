import AppKit
import CoreGraphics
import ScreenCaptureKit
import UniformTypeIdentifiers
import AnnoteCore

extension CaptureDisplay {
    /// The displays as the capture sees them: Quartz frame (points, top left origin) and the pixel scale.
    @MainActor static func all(_ screens: [NSScreen] = NSScreen.screens) -> [CaptureDisplay] {
        screens.compactMap { s in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(n.uint32Value)
            return CaptureDisplay(id: id, frame: CGDisplayBounds(id), scale: s.backingScaleFactor)
        }
    }
}

/// The real `ScreenCapture` (Services.swift). PRD 5.3: one selection. Hover outlines a window, a click saves it. A press that
/// moves draws a box, and release saves it. Esc saves nothing.
///
/// NOT RUN WITH A GRANT. Screen Recording is off for the shell this was written in, so `select` here returns `.noPermission`
/// and the ScreenCaptureKit calls below have never produced an image. Every line after the permission check is written from the
/// headers and from memory. `lastFacts` records what happened on the owner's Mac.
@MainActor public final class SystemScreenCapture: ScreenCapture {
    /// What the last selection did, with no titles and no pixels. For the owner's diagnostics.
    public var lastFacts: SelectionFacts? { lastSession?.facts }
    private var lastSession: SelectionSession?
    /// Why the last capture failed, as an error domain and code. Never a title or content.
    public private(set) var lastFailure: String?
    private var busy = false
    /// Esc as a global key while a selection is up, so Esc still cancels after the person switched app or desktop.
    private let escape: HotkeyRegistrar

    public init(escape: HotkeyRegistrar? = nil) { self.escape = escape ?? CarbonHotkeyRegistrar() }

    public var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    /// Shows the system prompt the first time. Afterwards macOS only points to System Settings. A grant may need a restart (unverified).
    public func requestPermission() { _ = CGRequestScreenCaptureAccess() }

    /// `tccutil reset ScreenCapture <this app's id>`, then the system prompt. Checked 2026-12-12: the reset needs no sudo for an app's own id,
    /// and it names only `Bundle.main`'s id with fixed arguments, so it cannot touch another app. A build with no bundle (swift run) has no id
    /// and only asks. ASSUMED, not run on a real stale entry: that the prompt shows straight after the reset.
    public func resetPermission() {
        if let id = Bundle.main.bundleIdentifier {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil"); p.arguments = ["reset", "ScreenCapture", id]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil { p.waitUntilExit() }
        }
        requestPermission()
    }

    public func select(_ req: SelectionRequest) async -> CaptureOutcome {
        guard hasPermission else { return .noPermission }
        guard !busy else { return .cancelled }      // a second hotkey press while one selection is up
        busy = true; defer { busy = false }
        lastFailure = nil

        let own = ProcessInfo.processInfo.processIdentifier
        guard let session = SelectionSession(ownPID: own, takesKeyboard: req.takesKeyboard, escape: escape) else { return .failed }
        lastSession = session
        let choice = await session.run()
        defer { session.dispose() }

        do {
            switch choice {
            case .nothing:
                return .cancelled
            case .window(let w):
                var shot = try await shoot(window: w, ownPID: own, hide: session.overlayIDs)
                shot.leftFrontApp = session.leftFrontApp
                return .saved(shot)
            case .area(let r):
                var request = req
                // The person went to another app or desktop first: the label from the hotkey would be wrong. Take it from the window under the box.
                if session.leftFrontApp, let l = WindowSnap.label(at: r.center, in: WindowList.current(), excludingPID: own) {
                    request.frontApp = l.app; request.frontWindow = l.window
                }
                var shot = try await shoot(area: r, request: request, ownPID: own, hide: session.overlayIDs)
                shot.leftFrontApp = session.leftFrontApp
                return .saved(shot)
            }
        } catch {
            let e = error as NSError
            lastFailure = "\(e.domain) \(e.code)"       // the error text can carry a window title, so it is not kept
            // The preflight said yes but ScreenCaptureKit says no: a grant that has not taken effect yet (unverified: whether it needs a restart).
            if e.domain == SCStreamErrorDomain && e.code == Self.userDeclined { return .noPermission }
            return .failed
        }
    }

    // MARK: ScreenCaptureKit. ASSUMED throughout: none of this has returned an image on this Mac.

    private struct Failure: Error {}
    private static let userDeclined = -3801      // SCStreamErrorUserDeclined

    private func shoot(window w: WindowInfo, ownPID: Int32, hide: Set<UInt32>) async throws -> Shot {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let target = content.windows.first(where: { $0.windowID == w.id }) else { throw Failure() }
        // Only the one window is drawn, so nothing of Annote's can appear in it. No exclusion list applies to this filter kind.
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let frame = target.frame.width > 0 && target.frame.height > 0 ? target.frame : w.frame
        guard let plan = CapturePlan.window(frame, displays: CaptureDisplay.all()) else { throw Failure() }

        let config = SCStreamConfiguration()
        // ASSUMED: without this the single-window image has its shadow, and is bigger than the size we report.
        config.ignoreShadowsSingleWindow = true
        // The system says how big this filter's content is. Ours (frame times scale) is the fallback.
        let info = SCShareableContent.info(for: filter)
        let scale = info.pointPixelScale > 0 ? CGFloat(info.pointPixelScale) : plan.scale
        let size = info.contentRect.width > 0 && info.contentRect.height > 0 ? info.contentRect.size : frame.size
        config.width = CapturePlan.pixels(size.width, scale); config.height = CapturePlan.pixels(size.height, scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.scalesToFit = false
        let png = try await png(filter, config)
        return Shot(png: png, app: w.app, window: w.title.isEmpty ? (target.title ?? "") : w.title,
                    size: WindowSnap.sizeText(CGRect(origin: .zero, size: size)))
    }

    private func shoot(area r: CGRect, request: SelectionRequest, ownPID: Int32, hide: Set<UInt32>) async throws -> Shot {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let plan = CapturePlan.area(r, displays: CaptureDisplay.all()),
              let display = content.displays.first(where: { $0.displayID == plan.displayID }),
              let source = plan.sourceRect else { throw Failure() }
        // The overlay (by window number) and every window of Annote's own: the island and the note card must not be in the shot.
        let hidden = content.windows.filter { hide.contains($0.windowID) || $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: hidden)

        let config = SCStreamConfiguration()
        config.sourceRect = source          // ASSUMED: points, origin at the top left of this display
        let scale = SCShareableContent.info(for: filter).pointPixelScale
        let k = scale > 0 ? CGFloat(scale) : plan.scale
        config.width = CapturePlan.pixels(source.width, k); config.height = CapturePlan.pixels(source.height, k)
        config.showsCursor = false
        config.captureResolution = .best
        let png = try await png(filter, config)
        return Shot(png: png, app: request.frontApp, window: request.frontWindow, size: plan.sizeText)
    }

    private func png(_ filter: SCContentFilter, _ config: SCStreamConfiguration) async throws -> Data {
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let data = Self.encodePNG(image) else { throw Failure() }
        return data
    }

    nonisolated static func encodePNG(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
