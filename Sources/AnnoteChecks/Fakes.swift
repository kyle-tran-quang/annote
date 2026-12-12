import Foundation
import CoreGraphics
import AnnoteCore
@testable import AnnoteApp

@MainActor final class FakeClipboard: Clipboard {
    var text: String?; var image: Data?; var reads = 0, writes: [String] = []
    /// What `write(png:text:)` was given, in order. The protocol's default does nothing, so without this a check could not see an image copy.
    var pngs: [(png: Data, text: String?)] = []
    func readString() -> String? { reads += 1; return text }
    func readImage() -> Data? { image }
    func write(_ s: String) { text = s; writes.append(s) }
    func write(png: Data, text: String?) { pngs.append((png, text)) }
}
@MainActor final class FakeFront: FrontApp { var bundleID: String? = "com.apple.Notes"; var name = "Notes"; var windowTitle = "Untitled" }
@MainActor final class FakeCapture: ScreenCapture {
    var hasPermission = true; var requested = 0; var outcome: CaptureOutcome = .saved(Shot(png: Data([1]), app: "Notes", window: "Untitled", size: "640 x 420"))
    var selects: [SelectionRequest] = []; var gate: CheckedContinuation<Void, Never>?; var hold = false
    func select(_ req: SelectionRequest) async -> CaptureOutcome {
        selects.append(req)
        if hold { await withCheckedContinuation { gate = $0 } }
        return outcome
    }
    func requestPermission() { requested += 1 }
    /// Clears this app's own entry and asks again. Counted, never run: a check must not call `tccutil`.
    var resets = 0
    func resetPermission() { resets += 1; requestPermission() }
    func release() { gate?.resume(); gate = nil }
}
/// Speech Recognition and Microphone as one thing, with no prompt. `request()` grants unless `refuse` is set.
@MainActor final class FakeVoice: VoiceAccess {
    var isAvailable = true, isGranted = false, isRefused = false, refuse = false, requests = 0
    var refusedPane: URL? { SettingsLogic.privacyPane("Privacy_Microphone") }
    func request() async { requests += 1; if refuse { isRefused = true } else { isGranted = true } }
}
@MainActor final class FakeHotkeys: HotkeyRegistrar {
    var registered: [Hotkey] = []; var current: Hotkey?; var refuse: HotkeyProblem?; var handler: (() -> Void)?
    func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? {
        registered.append(h); if let r = refuse { return r }
        current = h; self.handler = handler; return nil     // the old one is only released after the new one worked
    }
    func unregister() { current = nil }
}
@MainActor final class FakeSystem: SystemShortcutReader { var list: [SystemShortcut] = []; func read() -> [SystemShortcut] { list } }
@MainActor final class FakeCorners: CornerReader { var values: [Corner: Int] = [:]; func read() -> [Corner: Int] { values } }
/// Timers run when the test says so, so nothing waits on a clock.
final class FakeScheduler: Scheduler {
    var pending: [String: (Double, @MainActor () -> Void)] = [:]
    @MainActor func after(_ seconds: Double, _ key: String, _ fire: @escaping @MainActor () -> Void) { pending[key] = (seconds, fire) }
    @MainActor func cancel(_ key: String) { pending[key] = nil }
    @MainActor func fire(_ key: String) { if let p = pending.removeValue(forKey: key) { p.1() } }
}

@MainActor struct Rig {
    let model: AppModel, clip = FakeClipboard(), front = FakeFront(), cap = FakeCapture(), keys = FakeHotkeys(), voice = FakeVoice()
    let sys = FakeSystem(), corners = FakeCorners(), sched = FakeScheduler(), root: URL, defaults: UserDefaults, suite: String
    init(root: URL? = nil, suite: String? = nil) {
        let fresh = suite == nil
        let suite = suite ?? "annote-check-\(UUID().uuidString)"
        self.root = root ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-rig-\(UUID().uuidString)")
        self.suite = suite
        // A suite name writes a real plist into ~/Library/Preferences, one per rig. Start from a clean domain and remove it again in cleanup().
        // A relaunch (an existing suite) must keep what the first run saved. Only a brand new rig starts clean.
        if fresh { UserDefaults().removePersistentDomain(forName: suite) }
        defaults = UserDefaults(suiteName: suite)!
        let v = Vault(root: self.root); v.trasher = Vault.removing
        model = AppModel(vault: v, clipboard: clip, front: front, capture: cap, hotkeys: keys, systemShortcuts: sys, corners: corners, scheduler: sched, defaults: defaults)
        model.voiceAccess = voice
        model.start()
    }
    func cleanup() {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
        // removePersistentDomain empties the domain but can leave the file. Remove the file as well.
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(suite).plist")
        try? FileManager.default.removeItem(at: f)
    }
    /// Lets the Task started by a save finish.
    func settle() async { for _ in 0..<20 { await Task.yield() } }
}
