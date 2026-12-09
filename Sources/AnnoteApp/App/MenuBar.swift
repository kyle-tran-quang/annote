import AppKit
import Observation
import AnnoteCore

/// The menu bar icon and its menu (PRD 5.11): Open Annote, Settings, Disable or Enable Notch gestures, Quit Annote.
/// No item has a key equivalent. The menu works only while it is open, and every item is one click.
@MainActor final class MenuBar: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let openLibrary: () -> Void
    private let openSettings: () -> Void
    private var item: NSStatusItem?
    private let gesturesItem = NSMenuItem()

    init(model: AppModel, openLibrary: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.model = model; self.openLibrary = openLibrary; self.openSettings = openSettings
        super.init()
    }

    func install() {
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        s.button?.image = Self.icon()
        s.button?.setAccessibilityLabel(Words.appName)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(entry(Words.menuOpen, #selector(openLibraryClicked)))
        menu.addItem(entry(Words.menuSettings, #selector(openSettingsClicked)))
        menu.addItem(.separator())
        gesturesItem.target = self; gesturesItem.action = #selector(toggleGestures)
        menu.addItem(gesturesItem)
        menu.addItem(.separator())
        menu.addItem(entry(Words.menuQuit, #selector(quit)))
        s.menu = menu
        item = s
        syncGestures()
        track()
    }

    func remove() { if let item { NSStatusBar.system.removeStatusItem(item) }; item = nil }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    // MARK: state

    static func gesturesTitle(on: Bool) -> String { on ? Words.menuGesturesOff : Words.menuGesturesOn }

    private func syncGestures() { gesturesItem.title = Self.gesturesTitle(on: model.notchGestures) }
    /// Follows `model.notchGestures` for as long as the app runs. The menu title is also set when the menu opens.
    private func track() {
        withObservationTracking { _ = model.notchGestures } onChange: { [weak self] in
            Task { @MainActor in self?.syncGestures(); self?.track() }
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) { syncGestures() }

    @objc private func openLibraryClicked() { openLibrary() }
    @objc private func openSettingsClicked() { openSettings() }
    @objc private func toggleGestures() { model.setNotchGestures(!model.notchGestures) }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: icon

    /// A monochrome template image drawn in code, so no asset is needed: the A and dot of the app icon (DockIcon.swift, option 6a).
    /// The system colours it for light, dark and the menu bar's own tint.
    static func icon(size: CGFloat = 18) -> NSImage { DockIcon.menuBarImage(size: size) }
}

/// A menu bar app has no visible main menu, but macOS still looks in it for key equivalents. Without an Edit menu,
/// Command-V does nothing in the project name field and in the Library's search.
/// Only Cut, Copy, Paste and Select All. No Close (Command-W) and no Undo: while the island has the keyboard Annote may hear these keys,
/// and AGENTS.md says to intercept nothing else. Nothing here is drawn: an accessory app has no visible menu bar.
/// ASSUMED from general macOS behaviour, not run here: that an accessory app needs this menu for Command-V to reach a text field.
@MainActor enum MainMenu {
    /// Menu items need an object to call. Held here so it lives as long as the menu.
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }
    private static var actions: [Action] = []
    private static let quitTarget = QuitTarget()

    /// True while an island panel is the key window: the island has the keyboard, so Command-Q must not quit the app.
    /// Read at the moment of the key, not when the menu was built. Replaced in checks to answer without a real panel.
    static var islandHasKeyboard: () -> Bool = { NSApp.keyWindow is IslandPanel }

    /// The Quit item's target. Command-Q reaches `quit` only when `validateMenuItem` allows it, so a click on the menu entry still works
    /// (the island cannot be key while the menu is open from the Dock icon or the menu bar), and the key does nothing while the island is typing.
    @MainActor final class QuitTarget: NSObject, NSMenuItemValidation {
        @objc func quit(_ sender: Any?) { NSApp.terminate(sender) }
        func validateMenuItem(_ item: NSMenuItem) -> Bool { !MainMenu.islandHasKeyboard() }
    }
    /// Only a name, so a check can find this item and tell it from the others.
    final class QuitItem: NSMenuItem {}

    /// The app menu and Edit. While the Library window is open the app has a Dock icon, and macOS then draws this menu: its first menu
    /// is the app menu, named after the app, and it must hold Settings and Quit or the app would have no way to quit from here.
    /// Quit has Command-Q (owner, 2026-12-09). It used to have none, because the island can have the keyboard and AGENTS.md says to intercept
    /// nothing else. So the key is live only while the island does NOT have the keyboard: `QuitItem` turns the item off at the moment of the
    /// keystroke when an island panel is the key window, and the key then does nothing here. Settings keeps no key equivalent.
    /// ASSUMED, not run here: that macOS titles the first menu with the app's name by itself, and that it asks the item to validate before
    /// it handles a key equivalent (AppKit documents `validateMenuItem` for this).
    static func install(openSettings: @escaping () -> Void = {}) {
        let main = NSMenu()
        let app = NSMenu(title: Words.appName)
        let settings = Action(openSettings); actions = [settings]
        let settingsItem = NSMenuItem(title: Words.menuSettings, action: #selector(Action.fire), keyEquivalent: "")
        settingsItem.target = settings
        app.addItem(settingsItem)
        app.addItem(.separator())
        let quit = QuitItem(title: Words.menuQuit, action: #selector(QuitTarget.quit(_:)), keyEquivalent: "q")
        quit.target = quitTarget
        app.addItem(quit)
        let appItem = NSMenuItem(title: Words.appName, action: nil, keyEquivalent: ""); appItem.submenu = app
        main.addItem(appItem)
        let edit = NSMenu(title: "Edit")
        // No Undo or Redo: AGENTS.md says Undo is a button and never Command-Z, and this menu is live while the island has the keyboard.
        for (title, sel, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                  ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: sel, keyEquivalent: key)
        }
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: ""); editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
