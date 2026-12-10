import AppKit
import Observation
import AnnoteCore

// ============================================================================================================
// THE ONE PLACE THAT NAMES THE REAL SERVICES. Connecting the other agents' work is an edit to `Services.live()` below
// (and deleting Stubs_DELETE_ME.swift). Nothing else in App/ or Settings/ names a concrete service class.
// ============================================================================================================

/// What the app needs from a corner monitor. `HotCornerMonitor` (Input/) has this shape already.
@MainActor protocol CornerMonitoring: AnyObject {
    var corner: Corner? { get set }
    var onFire: () -> Void { get set }
}
extension HotCornerMonitor: CornerMonitoring {}
extension HotkeyRecorder: HotkeyRecording {}

/// What the island and the Library can ask the app to open. Settings is a page of the Library window, so `settings` brings that window
/// forward on that page. The menu bar, the island's fix button and first run all call it.
@MainActor struct OpenActions {
    var library: () -> Void
    var settings: () -> Void
    /// The Library window on one item's page. A row in the island panel calls it.
    var item: (Int) -> Void = { _ in }
}

@MainActor struct Services {
    var clipboard: Clipboard
    var front: FrontApp
    var capture: ScreenCapture
    var hotkeys: HotkeyRegistrar
    var systemShortcuts: SystemShortcutReader
    var corners: CornerReader
    var scheduler: Scheduler
    var secondsSinceKey: () -> Double
    var cornerMonitor: CornerMonitoring
    var recorder: HotkeyRecording
    /// The island and the Library need the model, so they are made after it. Each returns what shows its window.
    var makeIsland: (_ model: AppModel, _ open: OpenActions) -> () -> Void
    /// Returns three closures: show the Library, show it on the Settings page, and show it on one item.
    var makeLibrary: (_ model: AppModel, _ recorder: HotkeyRecording) -> (show: () -> Void, showSettings: () -> Void, showItem: (Int) -> Void)

    /// The real services, by the names the Input, Capture, Island and Library files actually use.
    static func live() -> Services {
        Services(
            clipboard: PasteboardClipboard(),
            front: WorkspaceFrontApp(),
            capture: SystemScreenCapture(),
            hotkeys: CarbonHotkeyRegistrar(),
            systemShortcuts: SymbolicHotkeysReader(),
            corners: DockCornerReader(),
            scheduler: TimerScheduler(),
            secondsSinceKey: TypingClock.secondsSinceKey,
            cornerMonitor: HotCornerMonitor(),
            recorder: HotkeyRecorder(),
            makeIsland: { model, open in
                let c = IslandController(model: model)
                c.openSettings = open.settings
                c.openLibrary = open.library
                c.openItem = open.item
                c.panelMic = PanelMic(model: model)
                let mic = MicBridge(model: model)
                c.onMic = { [weak c] in mic.toggle(); c?.micState = mic.state }
                // The button also has to change when dictation ends by itself, so follow the bridge's state.
                Wiring.follow({ mic.state }) { c.micState = $0 }
                return { c.start() }
            },
            makeLibrary: { model, recorder in
                let c = LibraryWindowController(model: model, recorder: recorder)
                return (show: { c.show() }, showSettings: { c.showSettings() }, showItem: { c.show(item: $0) })
            })
    }
}

/// How the pieces are connected. Free functions of the model and the services, so they can be checked without a window.
@MainActor enum Wiring {
    /// The monitor watches the model's corner, and watches nothing while saving is paused (UX 2.4).
    /// The fire reads macOS again first: if the user gave the corner a macOS action since we last looked, the model turns the corner
    /// off and says so in the island, and no save happens. UNVERIFIED: that the Dock's setting reads fresh at that moment.
    static func wireCorner(_ model: AppModel, _ monitor: CornerMonitoring) {
        monitor.onFire = { [weak model] in
            guard let model else { return }
            model.refreshSystem()
            if model.isCornerActive { model.cornerFired() }
        }
        follow({ model.paused ? nil : model.corner }) { monitor.corner = $0 }
    }

    /// PRD 12, "how Annote learns the corner setting changed": it re-reads macOS on launch (model.start), when the Settings window opens,
    /// when Annote becomes the active app, when the island panel opens, and when the corner fires. There is no polling.
    /// UNVERIFIED: that macOS posts nothing a third party can listen to when Hot Corners change, which is why these moments are used.
    static func refreshWhenNeeded(_ model: AppModel, center: NotificationCenter = .default, queue: OperationQueue? = .main) {
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: queue) { [weak model] _ in
            MainActor.assumeIsolated { model?.refreshSystem() }
        }
        var wasPanel = false
        follow({ model.view == .panel }) { isPanel in
            if isPanel && !wasPanel { model.refreshSystem() }
            wasPanel = isPanel
        }
    }

    /// Runs `apply` now and again each time `read` would give a different answer. Observation says a value was touched, not that it
    /// changed, so the value is compared here and `apply` runs only on a real change.
    static func follow<T: Equatable>(_ read: @escaping () -> T, _ apply: @escaping (T) -> Void) {
        var last: T?
        func step() {
            let v = withObservationTracking { read() } onChange: { Task { @MainActor in step() } }
            if v != last { last = v; apply(v) }
        }
        step()
    }
}
