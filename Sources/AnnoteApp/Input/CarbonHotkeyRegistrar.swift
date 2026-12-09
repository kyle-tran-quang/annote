import AppKit
import Carbon.HIToolbox
import AnnoteCore

/// The save hotkey through Carbon `RegisterEventHotKey`. It needs no Accessibility or Input Monitoring permission, and a press
/// is delivered to this app only (the key is not passed on to the app in front).
/// One registrar is meant to live as long as the app. It does not release its hotkey when freed.
@MainActor public final class CarbonHotkeyRegistrar: HotkeyRegistrar {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var hotkeys: [UInt32: Hotkey] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    private static let signature: OSType = 0x414E_4F54      // 'ANOT'

    private var ref: EventHotKeyRef?
    public private(set) var id: UInt32 = 0
    private var current: Hotkey?

    public init() {}

    /// The new combination is registered first. The old one is released only after that worked, so a refused combination
    /// never leaves the user without a shortcut.
    /// `.taken` is NOT a full conflict check. Carbon (CarbonEvents.h) returns `eventHotKeyExistsErr` only when another process holds the same
    /// combination ALSO as exclusive. Exclusive is requested here so that is the case reported. An app that registers non-exclusively
    /// (Raycast, Alfred and others may) is not seen, and which app gets the key is then undefined. UNVERIFIED against those apps.
    /// What macOS itself uses is checked separately, by `HotkeyRule` against `SymbolicHotkeysReader`.
    public func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? {
        // The same combination again is not a conflict with ourselves. Carbon would refuse it, so keep the registration and swap the handler.
        if ref != nil, let c = current, c.keyCode == h.keyCode, c.modifiers == h.modifiers {
            Self.handlers[id] = handler; Self.hotkeys[id] = h; current = h; return nil      // same keys, maybe a new label
        }
        if let p = Self.installHandler() { return p }

        let newID = Self.nextID
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(h.keyCode, h.modifiers, EventHotKeyID(signature: Self.signature, id: newID),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &newRef)
        guard status == noErr, let newRef else {
            return status == OSStatus(eventHotKeyExistsErr) ? .taken : .failed(Int(status))
        }
        Self.nextID += 1
        unregister()                                  // only now that the new one is live
        ref = newRef; id = newID; current = h
        Self.handlers[newID] = handler; Self.hotkeys[newID] = h
        return nil
    }

    public func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        Self.handlers[id] = nil; Self.hotkeys[id] = nil
        ref = nil; current = nil; id = 0
    }

    private static func installHandler() -> HotkeyProblem? {
        if handlerInstalled { return nil }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let s = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard s == noErr, hk.signature == CarbonHotkeyRegistrar.signature else { return OSStatus(eventNotHandledErr) }
            let id = hk.id
            // Not inside the Carbon callback: the handler may open windows or start a nested run loop.
            DispatchQueue.main.async { MainActor.assumeIsolated { CarbonHotkeyRegistrar.press(id) } }
            return noErr
        }, 1, &spec, nil, nil)
        guard status == noErr else { return .failed(Int(status)) }
        handlerInstalled = true
        return nil
    }

    /// While Settings is recording a new combination, a press of the current one is the combination being recorded. It must not save an item.
    /// Only when the recorder really takes it. If nothing is recording (or the recorder is gone) the press saves as normal.
    public static func press(_ id: UInt32) {
        if HotkeyRecorder.isRecording, let h = hotkeys[id], HotkeyRecorder.receive(h) { return }
        handlers[id]?()
    }
}
