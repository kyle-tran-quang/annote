import AppKit
import AnnoteCore
@testable import AnnoteApp

/// The double tap shortcut, the registrar that chooses between it and Carbon, the notice that stays closed across launches, and the Screen
/// Recording reset (owner, 2026-12-12). Everything here is driven with fake samples and a fake clock. Nothing presses a key.
///
/// What no check here can say: that `CGEventSource.flagsState` reports a modifier held while another app is in front and Annote has no
/// window key, and whether 50 ms sampling feels instant. Both need a real keyboard on the owner's Mac. `tccutil` is never run: the fake
/// capture counts the call.
@MainActor func doubleTapChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    let cmd = Hotkey.cmd, opt = Hotkey.option, ctrl = Hotkey.control, shift = Hotkey.shift

    /// Plays a script of (seconds from start, modifiers held, key or click count) through a detector. Returns what fired and when.
    func play(_ target: UInt32?, _ script: [(Double, UInt32, Int)]) -> [(Double, UInt32)] {
        var d = DoubleTapDetector(target: target), out: [(Double, UInt32)] = []
        for (t, held, act) in script { if let m = d.feed(time: t, held: held, activity: act) { out.append((t, m)) } }
        return out
    }
    func fires(_ target: UInt32?, _ script: [(Double, UInt32, Int)]) -> Bool { !play(target, script).isEmpty }

    // ---------- the detector ----------
    do {
        let good: [(Double, UInt32, Int)] = [(0, 0, 0), (0.10, cmd, 0), (0.18, 0, 0), (0.30, cmd, 0), (0.38, 0, 0)]
        check("tap: Command twice fires, once, at the second release", play(cmd, good).count == 1 && play(cmd, good)[0].0 == 0.38 && play(cmd, good)[0].1 == cmd)
        for (n, m) in [("Option", opt), ("Control", ctrl), ("Shift", shift)] {
            check("tap: \(n) twice fires", fires(m, [(0, 0, 0), (0.1, m, 0), (0.18, 0, 0), (0.3, m, 0), (0.38, 0, 0)]))
        }
        check("tap: no target accepts any of the four, and says which", play(nil, good).first?.1 == cmd && play(nil, [(0, 0, 0), (0.1, opt, 0), (0.18, 0, 0), (0.3, opt, 0), (0.38, 0, 0)]).first?.1 == opt)
        check("tap: Command twice does not fire a watcher set to Option", !fires(opt, good))
        check("tap: once does not fire", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (1.0, 0, 0)]))
        check("tap: it fires on release, not on the second press", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0)]))

        // The ones that must NOT fire, because the modifier was being used for something else.
        check("tap: Command C, Command C does not fire (a key between press and release)", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.15, cmd, 1), (0.2, 0, 1), (0.3, cmd, 1), (0.34, cmd, 2), (0.4, 0, 2)]))
        check("tap: Command, then Command C, does not fire (the second tap has a key)", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.33, cmd, 1), (0.38, 0, 1)]))
        check("tap: a click while Command is down does not count (Command click)", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.15, cmd, 1), (0.2, 0, 1), (0.3, cmd, 1), (0.38, 0, 1)]))
        check("tap: a scroll counts as use too", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.33, cmd, 1), (0.38, 0, 1)]))
        check("tap: a key typed between the two taps cancels it", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.22, 0, 1), (0.3, cmd, 1), (0.38, 0, 1)]))
        check("tap: a hold longer than a tap does not count", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.6, 0, 0), (0.7, cmd, 0), (0.78, 0, 0)]))
        check("tap: a hold that ends late, seen only at release, does not count", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.9, 0, 0)]))
        check("tap: a second tap that starts too late does not fire", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.7, cmd, 0), (0.78, 0, 0)]))
        check("tap: two modifiers together is not a tap (Command Option)", !fires(cmd, [(0, 0, 0), (0.1, cmd | opt, 0), (0.18, 0, 0), (0.3, cmd | opt, 0), (0.38, 0, 0)]))
        check("tap: a second modifier joining the first spoils it (Command, then Shift)", !fires(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.12, cmd | shift, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.38, 0, 0)]))
        check("tap: Command held, Option tapped does not fire either", !fires(nil, [(0, 0, 0), (0.1, cmd, 0), (0.15, cmd | opt, 0), (0.2, cmd, 0), (0.25, 0, 0), (0.3, opt, 0), (0.35, 0, 0)]))

        // Three taps in a row: the third starts a new pair and must not fire alone, and a fourth would.
        let three = play(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.38, 0, 0), (0.5, cmd, 0), (0.58, 0, 0)])
        check("tap: a third tap straight after does not fire again", three.count == 1, "\(three.count)")
        let four = play(cmd, [(0, 0, 0), (0.1, cmd, 0), (0.18, 0, 0), (0.3, cmd, 0), (0.38, 0, 0), (0.5, cmd, 0), (0.58, 0, 0), (0.7, cmd, 0), (0.78, 0, 0)])
        check("tap: four taps are two pairs", four.count == 2, "\(four.count)")

        // Bits the detector must ignore: Fn and Caps Lock are not modifiers a person taps for a shortcut.
        check("tap: Caps Lock or Fn bits are not a tap", Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.capsLock.rawValue)) == 0 && Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.function.rawValue)) == 0)
        check("tap: flag bits turn into the Carbon bits the shortcut uses",
              Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.command.rawValue)) == cmd && Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.option.rawValue)) == opt
              && Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.control.rawValue)) == ctrl && Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.shift.rawValue)) == shift)
        check("tap: a device-specific bit does not hide the modifier (left Command sets 0x08 as well)", Hotkey.carbon(fromFlags: UInt(NSEvent.ModifierFlags.command.rawValue) | 0x08) == cmd)
    }

    // ---------- the shortcut value ----------
    do {
        let h = Hotkey.doubleTap(cmd)
        check("hotkey: a double tap is made for the four modifiers only", h != nil && Hotkey.doubleTap(0x4000) == nil && Hotkey.doubleTap(cmd | opt) == nil)
        check("hotkey: it is drawn as the symbol twice", h?.caps == ["⌘", "⌘"] && h?.display == "⌘⌘")
        check("hotkey: VoiceOver hears Command Command", SettingsLogic.spoken(h?.caps ?? []) == "Command Command", SettingsLogic.spoken(h?.caps ?? []))
        check("hotkey: it is a different shortcut from the same modifier plus a key", h != Hotkey(keyCode: 0, modifiers: cmd, key: "⌘"))
        let data = try? JSONEncoder().encode(h)
        check("hotkey: it survives being saved and read back", data.flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) } == h)
        // A shortcut saved by 1.2.1 has no doubleTap field. It must load as the key combination it was.
        let old = #"{"keyCode":49,"modifiers":6144,"key":"Space"}"#.data(using: .utf8)!
        check("hotkey: one saved by an older version still loads", (try? JSONDecoder().decode(Hotkey.self, from: old)) == Hotkey.default)
        check("hotkey: a double tap needs no Control or Option, and macOS cannot hold it", HotkeyRule.validate(h!, system: [SystemShortcut(id: 1, keyCode: 0, flags: SystemShortcuts.cmdFlag, name: "x")]) == nil)
        check("hotkey: a double tap of something that is not a modifier is refused", HotkeyRule.validate(Hotkey(keyCode: 0, modifiers: 0, key: "?", doubleTap: true), system: []) == .needsModifier)
        check("hotkey: plain Command plus a key is still refused", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: cmd, key: "K"), system: []) == .needsModifier)
        let keys = ["Space", "⌘", "⌃", "⌥", "⇧"].map { Hotkey.doubleTap(cmd)?.key == $0 }
        check("hotkey: the key name is the modifier symbol", keys[1])
    }

    // ---------- the model takes a double tap like any other shortcut ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let h = Hotkey.doubleTap(cmd)!
        check("model: it is accepted and registered", r.model.assignHotkey(h) == nil && r.keys.current == h && r.model.hotkey == h)
        check("model: it is remembered as a double tap", (r.defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) })?.doubleTap == true)
        let r2 = Rig(root: r.root, suite: r.suite)
        check("model: and used again at the next launch", r2.model.hotkey == h && r2.keys.current == h)
        r.keys.handler?()
        check("model: the double tap saves", r.model.view == .selecting || r.model.view == .card)
        check("model: Use default goes back to the key combination", r.model.resetHotkey() == nil && r.model.hotkey == .default && r.keys.current == .default)
    }

    // ---------- the registrar: Carbon for a combination, the watcher for a double tap ----------
    do {
        final class Carbon: HotkeyRegistrar {
            var live: Hotkey?, refuse: HotkeyProblem?, unregisters = 0
            func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem? { if let r = refuse { return r }; live = h; return nil }
            func unregister() { live = nil; unregisters += 1 }
        }
        let carbon = Carbon()
        var now = 0.0, held: UInt32 = 0, act = 0
        var made: [ModifierTapWatcher] = []
        let reg = SaveShortcutRegistrar(carbon: carbon, makeWatcher: { target, onTap in
            let w = ModifierTapWatcher(target: target, sampler: { .init(time: now, held: held, activity: act) }, onTap: onTap)
            made.append(w); return w
        })
        func tap(_ m: UInt32) { now += 0.1; held = m; made.last?.tick(); now += 0.08; held = 0; made.last?.tick() }
        var saved = 0

        check("registrar: a combination goes to Carbon and starts no watcher", reg.register(.default, handler: { saved += 1 }) == nil && carbon.live == .default && made.isEmpty && reg.current == .default)
        let dt = Hotkey.doubleTap(cmd)!
        check("registrar: a double tap starts a watcher and lets go of Carbon", reg.register(dt, handler: { saved += 1 }) == nil && made.count == 1 && made[0].isRunning && carbon.live == nil && reg.current == dt)
        made[0].tick()
        tap(cmd); now += 0.1; tap(cmd)
        check("registrar: two taps call the handler once", saved == 1, "\(saved)")
        tap(opt); now += 0.1; tap(opt)
        check("registrar: Option twice does not save when the shortcut is Command", saved == 1, "\(saved)")
        check("registrar: a refused combination keeps the double tap", { carbon.refuse = .taken; defer { carbon.refuse = nil }; return reg.register(.default, handler: {}) == .taken && reg.current == dt && made[0].isRunning }())
        check("registrar: moving back to a combination stops the watcher", reg.register(.default, handler: { saved += 1 }) == nil && !made[0].isRunning && carbon.live == .default && reg.current == .default)
        tap(cmd); now += 0.1; tap(cmd)
        check("registrar: and the old double tap no longer saves", saved == 1, "\(saved)")
        _ = reg.register(dt, handler: { saved += 1 })
        reg.unregister()
        check("registrar: pausing saving stops both", reg.current == nil && carbon.live == nil && made.last?.isRunning == false)

        // The watcher pauses while Settings records, so the recorder gets the tap and no item is saved.
        var recorderGot = 0
        let w = ModifierTapWatcher(target: cmd, sampler: { .init(time: now, held: held, activity: act) }, onTap: { _ in recorderGot += 1 })
        var paused = true; w.isPaused = { paused }
        w.start(); defer { w.stop() }
        func tapW(_ m: UInt32) { now += 0.1; held = m; w.tick(); now += 0.08; held = 0; w.tick() }
        tapW(cmd); now += 0.1; tapW(cmd)
        check("watcher: two taps while paused fire nothing", recorderGot == 0, "\(recorderGot)")
        paused = false
        tapW(cmd); now += 0.1; tapW(cmd)
        check("watcher: the same two taps fire once the pause is over, so the pause is what held it back", recorderGot == 1, "\(recorderGot)")
        paused = true; tapW(cmd); paused = false; now += 0.1; tapW(cmd)
        check("watcher: a pause forgets a half tap, so one tap before and one after is not a pair", recorderGot == 1, "\(recorderGot)")
        w.stop()
        tapW(cmd); now += 0.1; tapW(cmd)
        check("watcher: a stopped watcher reads nothing and fires nothing", !w.isRunning && recorderGot == 1, "\(recorderGot)")
    }

    // ---------- the pill, with gestures off, on a screen with no notch ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.model.islandOnNotchlessScreen = true
        r.model.setNotchGestures(false)
        check("pill: gestures off on a notchless screen hides the resting pill", r.model.islandHidden)
        r.model.hotkeyPressed(); await r.settle()
        check("pill: a save still shows the card", r.model.view == .card && !r.model.islandHidden, "\(r.model.view)")
        r.model.closeCard(.skip)
        check("pill: and it is hidden again after", r.model.islandHidden, "\(r.model.view)")
        r.model.show(.error(.saveFailed))
        check("pill: an error is still shown", !r.model.islandHidden)
        r.model.dismissError()
        check("pill: gestures on again, still hidden until the pointer rests at the top", { r.model.setNotchGestures(true); return r.model.islandHidden }())
        r.model.islandOnNotchlessScreen = false
        r.model.setNotchGestures(false)
        check("pill: a notch is never hidden, gestures or not", !r.model.islandHidden)
    }

    // ---------- a closed notice stays closed across launches ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        let nextSource = SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])
        r.sys.list = nextSource
        r.model.refreshSystem()
        check("notice: macOS holding the shortcut raises it", r.model.hotkeyNotice == .macOS("the next input source"))
        r.model.closeHotkeyNotice()
        let r2 = Rig(root: r.root, suite: r.suite)
        r2.sys.list = nextSource
        let m2 = AppModel(vault: Vault(root: r.root), clipboard: r2.clip, front: r2.front, capture: r2.cap, hotkeys: r2.keys, systemShortcuts: r2.sys, corners: r2.corners, scheduler: r2.sched, defaults: r.defaults)
        m2.start()
        check("notice: a closed notice stays closed at the next launch", m2.hotkeyProblem == .macOS("the next input source") && m2.hotkeyNotice == nil, "\(String(describing: m2.hotkeyNotice))")
        check("notice: the problem is still known, so Settings still says it", m2.hotkeyProblem != nil)
        r2.sys.list = []; m2.refreshSystem()
        check("notice: it is forgotten once the problem is gone", m2.hotkeyNotice == nil && r.defaults.string(forKey: "hotkeyNoticeClosed") == nil)
        r2.sys.list = nextSource; m2.refreshSystem()
        check("notice: and raised again if the problem comes back", m2.hotkeyNotice == .macOS("the next input source"))

        // A different shortcut with the same kind of problem is a new notice.
        m2.closeHotkeyNotice()
        r2.sys.list = nextSource + [SystemShortcut(id: 9, keyCode: 40, flags: SystemShortcuts.controlFlag | SystemShortcuts.optionFlag, name: "Spotlight")]
        check("notice: choosing another shortcut and having that held raises a new notice", {
            r.keys.refuse = nil; _ = m2.assignHotkey(Hotkey(keyCode: 38, modifiers: Hotkey.control | Hotkey.option, key: "J")); r2.sys.list = [SystemShortcut(id: 9, keyCode: 38, flags: SystemShortcuts.controlFlag | SystemShortcuts.optionFlag, name: "Spotlight")]
            m2.refreshSystem(); return m2.hotkeyNotice == .macOS("Spotlight") }())
        check("notice: the key does not carry the failure code", HotkeyProblem.failed(1).key == HotkeyProblem.failed(2).key)
    }

    // ---------- a shortcut macOS holds has a button to the page that turns it off ----------
    do {
        let nextSource = HotkeyProblem.macOS("the next input source")
        check("page: the input source shortcut goes to Keyboard Shortcuts", SystemSettingsPage.link(for: nextSource) == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts", SystemSettingsPage.link(for: nextSource) ?? "nil")
        check("page: so do Mission Control and screenshots", ["Mission Control", "application windows", "screenshots", "another macOS action"].allSatisfy { SystemSettingsPage.link(for: .macOS($0))?.hasSuffix("?Shortcuts") == true })
        check("page: Spotlight has its own", SystemSettingsPage.link(for: .macOS("Spotlight"))?.hasSuffix("?Spotlight") == true && SystemSettingsPage.link(for: .macOS("Finder search"))?.hasSuffix("?Spotlight") == true)
        check("page: another app holding it has no page, it is changed in that app", SystemSettingsPage.link(for: .taken) == nil)
        check("page: nor has a shortcut that is not allowed, or one that could not register", SystemSettingsPage.link(for: .needsModifier) == nil && SystemSettingsPage.link(for: .failed(1)) == nil)
        check("page: the fallback is the Keyboard pane with no section", SystemSettingsPage.fallback == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension" && !SystemSettingsPage.fallback.contains("?"))
        // Every name macOS can give a shortcut has a link, whatever it is called.
        check("page: every name `SystemShortcuts` can give gets a link", Set(SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]],
                                                                                                 "64": ["enabled": true, "value": ["parameters": [32, 49, 1048576], "type": "standard"]]]).map(\.name)).allSatisfy { SystemSettingsPage.link(for: .macOS($0)) != nil })

        // The opener: goes through QuietWindows so a check run opens nothing, and says which URL it would have opened.
        QuietWindows.resetOpened()
        SettingsLogic.openShortcutsPane(for: nextSource)
        check("opener: it opens the section link", QuietWindows.wouldHaveOpened.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts"], "\(QuietWindows.wouldHaveOpened)")
        QuietWindows.resetOpened()
        SettingsLogic.openShortcutsPane(for: .taken)
        check("opener: it opens nothing for a problem that has no page", QuietWindows.wouldHaveOpened.isEmpty)
        QuietWindows.resetOpened()

        // The fallback runs only outside the quiet gate, so drive it with a stub that refuses the first URL.
        QuietWindows.on = false
        var tried: [String] = []
        SettingsLogic.openShortcutsPane(for: nextSource, open: { tried.append($0.absoluteString); return tried.count > 1 })
        QuietWindows.on = true
        check("opener: if the section is refused it tries the Keyboard pane, so the button never does nothing",
              tried == ["x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts", "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"], "\(tried)")
        tried = []; QuietWindows.on = false
        SettingsLogic.openShortcutsPane(for: nextSource, open: { tried.append($0.absoluteString); return true })
        QuietWindows.on = true
        check("opener: when the section opens it does not open a second thing", tried.count == 1, "\(tried)")

        // The Settings row offers it exactly when macOS holds the shortcut, for the saved one and for a refused attempt.
        let r = Rig(); defer { r.cleanup() }
        let e = HotkeyEditor(model: r.model, recorder: FakeRecorder())
        check("row: no problem, no button", !e.offersMacOSPage && e.message == nil)
        r.sys.list = SystemShortcuts.parse(["61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])
        r.model.refreshSystem()
        check("row: macOS holds the saved shortcut, so it offers the page", e.offersMacOSPage && e.message?.contains("the next input source") == true)
        QuietWindows.resetOpened(); e.openMacOSPage()
        check("row: and the button opens the Keyboard Shortcuts page", QuietWindows.wouldHaveOpened.last?.absoluteString.hasSuffix("?Shortcuts") == true, "\(QuietWindows.wouldHaveOpened)")
        e.attempt = .taken
        check("row: a refused attempt that another app holds replaces it, with no button", !e.offersMacOSPage)
        e.attempt = .macOS("Spotlight")
        check("row: a refused attempt macOS holds offers the page for that one", e.offersMacOSPage)
        QuietWindows.resetOpened(); e.openMacOSPage()
        check("row: and it is the Spotlight page", QuietWindows.wouldHaveOpened.last?.absoluteString.hasSuffix("?Spotlight") == true, "\(QuietWindows.wouldHaveOpened)")
        e.attempt = nil; r.sys.list = []; r.model.refreshSystem()
        check("row: the problem going away takes the button away", !e.offersMacOSPage)
        QuietWindows.resetOpened()

        check("words: the button is counted and clean", Words.everyString.contains(Words.openKeyboardShortcuts) && Words.count(Words.openKeyboardShortcuts) <= 4)
        check("words: the old sentence is gone", !Words.everyString.contains { $0.contains("Or turn it off in System Settings") })
    }

    // ---------- Screen Recording: reset and ask, never only open System Settings ----------
    do {
        let r = Rig(); defer { r.cleanup() }
        r.cap.hasPermission = false
        r.model.hotkeyPressed(); await r.settle()
        check("screen: a save with no grant shows the error and resets once for this version", r.model.view == .error(.screenOff) && r.cap.resets == 1 && r.model.screenAsked, "\(r.cap.resets)")
        r.model.dismissError()
        r.model.hotkeyPressed(); await r.settle()
        check("screen: a second save does not reset again, it never prompts twice by itself", r.model.view == .error(.screenOff) && r.cap.resets == 1, "\(r.cap.resets)")
        check("screen: the error's button is Reset and allow, not Open System Settings", IslandError.screenOff.fix == Words.resetScreen && Words.resetScreen != Words.openSystemSettings)
        r.model.resetScreenAccess()
        check("screen: pressing it resets and asks, whatever happened before", r.cap.resets == 2, "\(r.cap.resets)")
        let s = SettingsState(model: r.model, recorder: FakeRecorder())
        s.resetScreen()
        check("screen: the Settings row does the same", r.cap.resets == 3, "\(r.cap.resets)")
        check("screen: the reset asks the system too", r.cap.requested >= 1)
        check("screen: the words are counted and clean", Words.everyString.contains(Words.resetScreen) && Words.count(Words.resetScreen) <= 4)
    }
}
