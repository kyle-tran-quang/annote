import AppKit
import AnnoteCore
@testable import AnnoteApp

// The Dock icon (the owner's request): shown while the Library window is open, unless "Show in Dock" is off in Settings.
// Quiet: `QuietWindows.setPolicy` records the policy and never sets it, so a run never puts an icon in the owner's Dock
// (see feedback-checks-stay-quiet). What a real Dock does with it is ASSUMED, see DockIcon.swift.

@MainActor func dockChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    func policy() -> NSApplication.ActivationPolicy { QuietWindows.policy }

    // ---- the rule ----
    libCheck("dock: window open and the switch on shows the icon", DockIcon.policy(windowOpen: true, enabled: true) == .regular)
    libCheck("dock: window closed hides it", DockIcon.policy(windowOpen: false, enabled: true) == .accessory)
    libCheck("dock: the switch off hides it even with the window open", DockIcon.policy(windowOpen: true, enabled: false) == .accessory)
    libCheck("dock: closed and off is hidden", DockIcon.policy(windowOpen: false, enabled: false) == .accessory)

    // ---- the setting ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        libCheck("dock: on by default", rig.model.dockIcon && rig.defaults.object(forKey: "dockIcon") == nil)
        rig.model.setDockIcon(false)
        libCheck("dock: turning it off is remembered", !rig.model.dockIcon && rig.defaults.bool(forKey: "dockIcon") == false && rig.defaults.object(forKey: "dockIcon") != nil)
        let again = AppModel(vault: rig.vault, clipboard: rig.clip, front: LibFront(), capture: LibCapture(), hotkeys: LibKeys(), systemShortcuts: LibSys(), corners: LibCorners(), scheduler: LibSched(), defaults: rig.defaults)
        libCheck("dock: a new launch reads it back", !again.dockIcon)
    }

    // ---- the window drives it ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary"); defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        let c = LibraryWindowController(model: rig.model)
        libCheck("dock: no icon before the window is opened", policy() == .accessory)
        c.show(); libSpin(3)
        libCheck("dock: opening the Library shows the icon", policy() == .regular)
        c.show(); libSpin(2)
        libCheck("dock: opening it again changes nothing", policy() == .regular)
        rig.model.setDockIcon(false); libSpin(3)
        libCheck("dock: turning the switch off removes the icon while the window stays open", policy() == .accessory && c.window?.isVisible == true)
        rig.model.setDockIcon(true); libSpin(3)
        libCheck("dock: turning it back on brings the icon back", policy() == .regular && c.window?.isVisible == true)
        c.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        libCheck("dock: closing the window removes the icon", policy() == .accessory)
        rig.model.setDockIcon(false); rig.model.setDockIcon(true); libSpin(3)
        libCheck("dock: the switch does nothing while the window is closed", policy() == .accessory)
        rig.model.setDockIcon(false); c.show(); libSpin(3)
        libCheck("dock: with the switch off, opening the Library shows no icon", policy() == .accessory)
        rig.model.setDockIcon(true); libSpin(3)
        libCheck("dock: turning it on with the window open shows the icon", policy() == .regular)
        c.window?.close(); libSpin(2)
        libCheck("dock: the real close ends in no icon", policy() == .accessory)
    }
    // A screenshot hides the window and shows it again. The app is still "open" the whole time.
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary"); defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        let c = LibraryWindowController(model: rig.model)
        c.show(); libSpin(3)
        c.state.hideWindow(); libSpin(2)
        libCheck("dock: hiding the window for a screenshot keeps the icon", policy() == .regular)
        c.window?.close(); libSpin(2)
    }
    // Quiet mode never touches the real activation policy
    libCheck("dock: a run of the checks leaves the real policy as it was (no icon in the owner's Dock)", NSApp.activationPolicy() == .accessory)

    // ---- the menu a Dock icon brings ----
    do {
        var opened = 0
        MainMenu.install(openSettings: { opened += 1 })
        let items = NSApp.mainMenu?.items ?? []
        libCheck("menu: app menu first, then Edit", items.map(\.title) == [Words.appName, "Edit"], "\(items.map(\.title))")
        let app = items.first?.submenu?.items ?? []
        libCheck("menu: the app menu holds Settings and Quit, in that order", app.filter { !$0.isSeparatorItem }.map(\.title) == [Words.menuSettings, Words.menuQuit], "\(app.map(\.title))")
        // Command-Q (owner, 2026-12-09). The only key equivalent in the app menu, and only live while the island does not have the keyboard.
        let quitItem = app.first { $0 is MainMenu.QuitItem } as? MainMenu.QuitItem
        libCheck("menu: Quit has Command-Q and nothing else in the app menu has a key", quitItem?.keyEquivalent == "q" && quitItem?.keyEquivalentModifierMask == .command && app.filter { $0 !== quitItem }.allSatisfy { $0.keyEquivalent.isEmpty }, "\(app.map { "\($0.title):\($0.keyEquivalent)" })")
        let saved = MainMenu.islandHasKeyboard; defer { MainMenu.islandHasKeyboard = saved }
        MainMenu.islandHasKeyboard = { false }
        libCheck("menu: Command-Q is live in the Library or Settings (the island has no keyboard)", quitItem.map { ($0.target as? MainMenu.QuitTarget)?.validateMenuItem($0) } == true)
        MainMenu.islandHasKeyboard = { true }
        libCheck("menu: Command-Q does nothing while the island has the keyboard (AGENTS.md: intercept nothing else)", quitItem.map { ($0.target as? MainMenu.QuitTarget)?.validateMenuItem($0) } == false)
        // NOT COVERED: the real rule, `NSApp.keyWindow is IslandPanel`. A panel only becomes key when it is ordered front, and a run of the
        // checks never shows a window or takes focus (QuietWindows). So the two answers above come from the closure, and the line that
        // reads the real key window is verified by reading it, and by a person pressing Command-Q with the island open. With no window key,
        // the real rule must say the island does not have the keyboard:
        MainMenu.islandHasKeyboard = saved
        libCheck("menu: with no window key the real rule says the island does not have the keyboard", !MainMenu.islandHasKeyboard())
        libCheck("menu: Edit keeps Cut, Copy, Paste and Select All, so paste still works", (items.last?.submenu?.items.map(\.title) ?? []) == ["Cut", "Copy", "Paste", "Select All"])
        if let s = app.first, let t = s.target, let a = s.action { _ = t.perform(a) }
        libCheck("menu: Settings runs the open-settings action", opened == 1, "\(opened)")
        libCheck("menu: Quit ends the app through terminate, and a click on the entry is never blocked by the island rule", quitItem?.action == #selector(MainMenu.QuitTarget.quit(_:)) && quitItem?.isEnabled == true)
    }

    // ---- the icon ----
    do {
        libCheck("dock icon: drawn, square", DockIcon.image(size: 128).size == NSSize(width: 128, height: 128))
        // Option 6a, read back from the real pixels: a white tile with its corners cut away, and a dark A with a dot inside it.
        if let data = DockIcon.png(size: 1024), let rep = NSBitmapImageRep(data: data) {
            libCheck("dock icon: 1024 pixels square", rep.pixelsWide == 1024 && rep.pixelsHigh == 1024, "\(rep.pixelsWide) x \(rep.pixelsHigh)")
            // The SVG's y runs down and the bitmap's rows run down too, so these are the SVG's own coordinates.
            func at(_ x: Int, _ y: Int) -> NSColor { rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) ?? .clear }
            libCheck("dock icon: the canvas corner is clear", at(4, 4).alphaComponent < 0.01 && at(1019, 1019).alphaComponent < 0.01)
            libCheck("dock icon: the tile's corner is cut away (the curve, not a square)", at(130, 130).alphaComponent < 0.5, "\(at(130, 130).alphaComponent)")
            libCheck("dock icon: the tile is white and opaque", { let c = at(200, 200); return c.alphaComponent > 0.99 && c.redComponent > 0.97 && c.greenComponent > 0.97 && c.blueComponent > 0.97 }(), "\(at(200, 200))")
            libCheck("dock icon: the left leg is dark (SVG point 400, 540)", at(400, 540).brightnessComponent < 0.15 && at(400, 540).alphaComponent > 0.99)
            libCheck("dock icon: the right leg is dark (SVG point 620, 540)", at(620, 540).brightnessComponent < 0.15)
            libCheck("dock icon: the dot is dark (SVG point 480, 612)", at(480, 612).brightnessComponent < 0.15)
            libCheck("dock icon: the space between the legs, above the dot, is white (SVG point 480, 520)", at(480, 520).brightnessComponent > 0.97, "\(at(480, 520))")
            libCheck("dock icon: the space between the dot and the legs is white (SVG point 480, 660)", at(480, 660).brightnessComponent > 0.97)
        } else { libCheck("dock icon: can be read back as pixels", false) }
        // The .icns that bundle.sh builds needs all ten sizes.
        do {
            let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-iconset-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: dir) }
            try DockIcon.writeIconset(to: dir)
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
            libCheck("dock icon: the iconset has the ten files iconutil expects", files.count == 10 && files.contains("icon_16x16.png") && files.contains("icon_512x512@2x.png"), "\(files)")
            let big = NSBitmapImageRep(data: (try? Data(contentsOf: dir.appendingPathComponent("icon_512x512@2x.png"))) ?? Data())
            let small = NSBitmapImageRep(data: (try? Data(contentsOf: dir.appendingPathComponent("icon_16x16.png"))) ?? Data())
            libCheck("dock icon: each file is its named size in pixels", big?.pixelsWide == 1024 && small?.pixelsWide == 16 && small?.pixelsHigh == 16, "\(String(describing: big?.pixelsWide)) \(String(describing: small?.pixelsWide))")
        } catch { libCheck("dock icon: the iconset is written", false, "\(error)") }
    }
    libCheck("dock: the label passes the banned-word and budget lists", Words.everyString.contains(Words.setDock) && Words.count(Words.setDock) <= 4)
}
