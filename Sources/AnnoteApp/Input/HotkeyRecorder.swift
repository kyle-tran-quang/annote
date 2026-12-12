import AppKit
import AnnoteCore

/// Captures the next key combination for the Settings "Change" button.
/// It uses a LOCAL key monitor, so it only sees keys while Annote's own Settings window has the keyboard. It cannot see, and never
/// touches, keys typed in other apps. It runs only between `start` and `stop`.
///
/// One case a local monitor cannot see: the combination that is registered right now. Carbon takes it before the app's key queue,
/// so `CarbonHotkeyRegistrar` hands it over through `receive` while recording, instead of saving an item.
@MainActor public final class HotkeyRecorder {
    /// True between `start` and `stop`, and only while a recorder is alive. It is derived, never stored, so a recorder that is freed
    /// without `stop()` (Settings closed mid-recording) cannot leave the save hotkey dead for the rest of the session.
    public static var isRecording: Bool { active != nil && active?.monitor != nil }
    private static weak var active: HotkeyRecorder?

    private var monitor: Any?
    /// Sees a modifier tapped twice while recording (owner, 2026-12-12). It reads state, so it needs no permission. See `ModifierTapWatcher`.
    private var taps: ModifierTapWatcher?
    private var resign: NSObjectProtocol?
    private var onKey: ((Hotkey) -> Void)?
    private var onCancel: (() -> Void)?
    public init() {}
    deinit {                                                            // `active` is weak, so isRecording is false again from here
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
    }

    /// `onKey` gets the combination as typed, even one that is not allowed. Whether it is allowed is `HotkeyRule`'s job.
    /// A plain Esc calls `onCancel`. Both stop the recording. A modifier tapped twice is a shortcut too (`Hotkey.doubleTap`).
    public func start(onKey: @escaping (Hotkey) -> Void, onCancel: @escaping () -> Void) {
        stop()
        Self.active = self
        self.onKey = onKey; self.onCancel = onCancel
        resign = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish(nil) }      // the user left Annote: stop listening, keep the old shortcut
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Read the event here, then hand only plain values to the main actor (NSEvent is not Sendable).
            let isRepeat = event.isARepeat, plainEsc = event.keyCode == 53 && Self.modifiers(of: event) == 0
            let hotkey = Self.hotkey(from: event)
            MainActor.assumeIsolated {
                if isRepeat { return }
                if plainEsc { self?.finish(nil); return }
                if let hotkey { self?.finish(hotkey) }      // a key with no name is swallowed, and recording goes on
            }
            return nil
        }
        let watcher = ModifierTapWatcher(target: nil) { [weak self] modifier in
            if let h = Hotkey.doubleTap(modifier) { self?.finish(h) }
        }
        watcher.start()
        taps = watcher
    }

    public func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
        taps?.stop()
        monitor = nil; resign = nil; taps = nil; onKey = nil; onCancel = nil
        if Self.active === self { Self.active = nil }
    }

    /// Used by the Carbon registrar for the current combination. Returns false when nothing is recording.
    @discardableResult static func receive(_ h: Hotkey) -> Bool {
        guard let r = active else { return false }
        r.finish(h)
        return true
    }

    private func finish(_ h: Hotkey?) {
        let key = onKey, cancel = onCancel
        stop()
        if let h { key?(h) } else { cancel?() }
    }

    // MARK: Conversion (pure, checked with synthetic events)

    /// Carbon modifier bits, which is what `Hotkey` and `RegisterEventHotKey` use.
    nonisolated static func modifiers(of event: NSEvent) -> UInt32 {
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return (f.contains(.control) ? Hotkey.control : 0) | (f.contains(.option) ? Hotkey.option : 0)
            | (f.contains(.shift) ? Hotkey.shift : 0) | (f.contains(.command) ? Hotkey.cmd : 0)
    }

    /// Public so checks can feed it synthetic events.
    nonisolated public static func hotkey(from event: NSEvent) -> Hotkey? {
        let code = UInt32(event.keyCode)
        let name: String
        if let special = Hotkey.specialKeyName(code) { name = special }
        else {
            // With no modifiers applied, Shift+1 reads "1" and not "!", and Option+E reads "E" and not a dead key.
            let raw = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
            let c = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !c.isEmpty else { return nil }
            name = c
        }
        return Hotkey(keyCode: code, modifiers: modifiers(of: event), key: name)
    }
}
