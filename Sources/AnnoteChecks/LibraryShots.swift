import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// `AnnoteChecks --shots <folder>` draws the Library window to PNG files with invented data, then exits.
// It is for looking at layout: this Mac's screen capture is not available to the shell, so the window is drawn offscreen.
// ASSUMED: an offscreen window drawn this way matches the on-screen one closely, but not exactly (no window shadow, no live blur behind it).

@MainActor func shotWindow(_ w: NSWindow, to url: URL) {
    guard let frame = w.contentView?.superview else { return }
    frame.layoutSubtreeIfNeeded()
    guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
    frame.cacheDisplay(in: frame.bounds, to: rep)
    if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
}

/// One run writes every scene twice: with the system's Liquid Glass on the three floating controls (`1-project-closeup.png`), and with
/// the older look forced (`1-project-closeup-fallback.png`, see `LibraryGlass`). An offscreen render does not draw glass, so the first
/// set shows those controls without their surface. The second set is what they draw on macOS 14 to 25 (as closely as this Mac can).
/// ASSUMED: macOS 26 and later draws the system's own chrome (sidebar, toolbar) the same in both sets. Only our three controls differ.
@MainActor func libraryShots(into dir: URL) {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let saved = LibraryGlass.forceFallback
    defer { LibraryGlass.forceFallback = saved }
    for fallback in [false, true] {
        LibraryGlass.forceFallback = fallback
        print(fallback ? "--- forced fallback (the macOS 14 to 25 look of our controls)" : "--- glass where this Mac has it")
        libraryScenes(into: dir, suffix: fallback ? "-fallback" : "")
    }
    firstRunShots(into: dir)
}

/// A folder holding only the poster, copied from `assets/` (the shots run from the repo root, as `scripts/check.sh` does). The welcome then
/// draws its still and starts no video player in the shots tool. Nil when the poster is not there, and the frame is drawn plain.
@MainActor private func posterOnlyBundle() -> Bundle? {
    let src = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("assets/showcase-poster.jpg")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("annote-shot-media", isDirectory: true)
    try? FileManager.default.removeItem(at: dir)
    guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(at: src, to: dir.appendingPathComponent("showcase-poster.jpg"))) != nil else { return nil }
    return Bundle(path: dir.path)
}

/// The first-run window in its three looks: the name, the try-it step, and the try-it step when the shortcut could not be registered.
@MainActor func firstRunShots(into dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func scene(_ name: String, step: FirstRun.Step, shortcutTaken: Bool = false, asked: Bool = false) {
        // An empty vault with the fake services, so the model is what a first launch has. `Rig` has no window of its own.
        let rig = Rig(); defer { rig.cleanup() }
        rig.cap.hasPermission = step != .allow          // the allow step is only ever shown while Screen Recording is off
        var model = rig.model
        if shortcutTaken {
            rig.keys.refuse = .taken
            model = AppModel(vault: Vault(root: rig.root), clipboard: rig.clip, front: rig.front, capture: rig.cap, hotkeys: rig.keys, systemShortcuts: rig.sys, corners: rig.corners, scheduler: rig.sched, defaults: rig.defaults)
            model.start()
        }
        let c = FirstRunWindowController(model: model, step: step, openSettings: {})
        c.mediaBundle = posterOnlyBundle() ?? .main
        if asked { c.flow.allow() }          // asks the fake capture once, so the button now opens System Settings
        c.show()
        guard let w = NSApp.windows.last(where: { $0.contentViewController is NSHostingController<FirstRunView> }) else { print("no window for \(name)"); return }
        w.appearance = NSAppearance(named: .aqua)
        libSpin(6); shotWindow(w, to: dir.appendingPathComponent("\(name).png")); print("wrote \(name).png")
        w.close()
    }
    // An offscreen window does not draw the video layer, so this shows the poster and the words. The video itself is not looked at here.
    scene("first-run-0-welcome", step: .welcome)
    scene("first-run-1-name", step: .name)
    scene("first-run-2a-allow", step: .allow)
    scene("first-run-2b-allow-asked", step: .allow, asked: true)
    scene("first-run-2-try", step: .tryIt)
    scene("first-run-3-try-shortcut-taken", step: .tryIt, shortcutTaken: true)
}

@MainActor private func libraryScenes(into dir: URL, suffix: String) {
    let rig = LibRig(); defer { rig.cleanup() }
    UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
    let c = LibraryWindowController(model: rig.model)
    let w = c.window!
    w.appearance = NSAppearance(named: .aqua)        // shots only: one unforced render in five came out dark, so the pictures stay comparable
    c.show(); w.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)

    func snap(_ name: String) { libSpin(8); shotWindow(w, to: dir.appendingPathComponent("\(name)\(suffix).png")); print("wrote \(name)\(suffix).png") }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let st = c.state

    rig.model.libraryProject = harbor; st.projectChanged(); st.setStop(.closeUp); snap("1-project-closeup")
    st.setStop(.bigPicture); snap("2-project-bigpicture")
    st.setStop(.closeUp)
    rig.model.libraryProject = nil; st.projectChanged(); snap("3-all-projects")
    rig.model.libraryProject = harbor; st.projectChanged()
    if let first = st.shownItems.first { st.selectedID = first.id }; snap("4-project-selected")
    // The item page (full window, carousel along the bottom, details on the right).
    if let item = st.shownItems.first(where: { $0.kind == .frame }) ?? st.shownItems.first {
        st.open(item: item.id); snap("11-item-page"); st.closeItem()
    }
    // The inspector column is not drawn in an offscreen window, so the detail is hosted on its own to look at its buttons.
    if let item = st.shownItems.first(where: { $0.kind == .image }) ?? st.shownItems.first {
        st.selectedID = item.id; st.pane = .detail
        let host = NSHostingView(rootView: LibraryItemDetail(state: st))
        let dw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        dw.appearance = NSAppearance(named: .aqua); dw.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 340, height: 760); libSpin(8)
        shotWindow(dw, to: dir.appendingPathComponent("10-item-detail\(suffix).png")); print("wrote 10-item-detail\(suffix).png")
        dw.close()
    }
    st.selectedID = nil
    // The sidebar is not drawn in an offscreen window either, so it is hosted on its own. Harbor has pictures (its tile is the newest one),
    // and Studio gets a chosen thumbnail, the case that was missing from the sidebar. The others show the letter.
    do {
        if let studio = rig.model.projects.first(where: { $0.name == "Studio" })?.id, let pic = rig.model.items.first(where: { $0.image != nil }) {
            if let png = try? Data(contentsOf: rig.model.vault.imageURL(pic)!) { try? rig.vault.setCoverImage(studio, png: png); rig.model.refresh() }
        }
        let host = NSHostingView(rootView: LibrarySidebar(state: st))
        let sw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
        sw.appearance = NSAppearance(named: .aqua); sw.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 260, height: 420); libSpin(10)
        shotWindow(sw, to: dir.appendingPathComponent("32-sidebar\(suffix).png")); print("wrote 32-sidebar\(suffix).png")
        sw.close()
    }
    // What the window really contains, read from AppKit and not guessed from the picture.
    func all<T: NSView>(_ type: T.Type, in v: NSView) -> [T] { (v as? T).map { [$0] } ?? [] + v.subviews.flatMap { all(type, in: $0) } }
    func every<T: NSView>(_ type: T.Type, in v: NSView) -> [T] { var out: [T] = []; if let t = v as? T { out.append(t) }; for c in v.subviews { out += every(type, in: c) }; return out }
    // About (PRD 5.14): a project with no text shows the placeholder, one with text shows it above the timeline.
    rig.model.libraryProject = harbor; st.projectChanged(); st.setStop(.closeUp); snap("8-about-empty")
    st.aboutDraft = "Guest checkout for first-time buyers.\nGoal: fewer drop-offs between cart and payment."; st.commitAbout(); snap("9-about-filled")
    st.aboutDraft = ""; st.commitAbout()
    // A project with nothing saved shows the small demo above the one line (owner, 2026-12-09). Studio has no items in the fixture.
    if let studio = rig.model.projects.first(where: { $0.name == "Studio" })?.id {
        // The demo plays by itself for about 3 s. One shot partway (the island open) and one after it has finished (the resting frame).
        rig.model.libraryProject = studio; st.projectChanged(); libSpin(6); shotWindow(w, to: dir.appendingPathComponent("39-empty-project-keys\(suffix).png")); print("wrote 39-empty-project-keys\(suffix).png")
        libSpin(3); snap("40-empty-project-mid")
        libSpin(25); snap("41-empty-project-rest")
        rig.model.libraryProject = harbor; st.projectChanged()
    }
    print("toolbar items: \(w.toolbar?.items.map(\.itemIdentifier.rawValue) ?? [])")
    for f in every(NSSearchField.self, in: w.contentView!.superview!) { print("search field frame in window: \(f.convert(f.bounds, to: nil)) (window width \(w.frame.width))") }
    if let table = every(NSTableView.self, in: w.contentView!).first(where: { $0.numberOfRows >= 3 }) {
        print("sidebar rows: \(table.numberOfRows), selected row: \(table.selectedRow)")
        for r in 0..<table.numberOfRows {
            let ok = table.delegate?.tableView?(table, shouldSelectRow: r) ?? true
            table.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false); libSpin(5)
            print("  row \(r): group row = \(table.delegate?.tableView?(table, isGroupRow: r) ?? false), shouldSelect = \(ok), table.selectedRow now \(table.selectedRow), libraryProject = \(String(describing: rig.model.libraryProject))")
        }
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false); libSpin(6)
        snap("5-all-projects-selected-by-click")
    }
    rig.model.libraryProject = harbor; st.projectChanged()
    st.setSidebar(false); libSpin(10); snap("6-sidebar-folded")
    print("sidebar folded: visible = \(st.sidebarVisible)")
    st.setSidebar(true); libSpin(8)
    // The card caption (owner, 2026-12-08): the note is the heading, the title is the small line, and a card with no note shows when it was saved.
    do {
        rig.model.libraryProject = harbor; st.projectChanged(); st.setStop(.closeUp)
        let bare = rig.model.items.first { $0.project == harbor && !$0.hasNote && $0.image != nil }
        let noted = rig.model.items.first { $0.project == harbor && $0.hasNote && $0.image != nil }
        print("  caption scene: no-note item #\(bare.map { String($0.id) } ?? "none"), noted item #\(noted.map { String($0.id) } ?? "none")")
        if let b = bare { st.query = b.title; libSpin(8); snap("22-card-no-note"); st.query = "" }
        if let n = noted { st.query = n.title; libSpin(8); snap("23-card-with-note"); st.query = "" }
        libSpin(4)
    }
    // Arrange (PRD 5.13): a story with three headings, some items placed and the rest under Not placed. Drawn for the UX review, because
    // the owner said Arrange "doesn't work very well" and nothing drew it before. One item is deleted first: the screen must hide it.
    do {
        rig.model.libraryProject = harbor; st.projectChanged(); st.mode = .arrange
        let mine = rig.model.items.filter { $0.project == harbor }.sorted { $0.created < $1.created }
        if mine.count >= 9 {
            st.arrange.addSection("Problem"); st.arrange.place(mine[0].id); st.arrange.place(mine[1].id)
            st.arrange.addSection("Process"); st.arrange.place(mine[2].id); st.arrange.place(mine[3].id); st.arrange.place(mine[4].id)
            st.arrange.addSection("Result"); st.arrange.place(mine[5].id)
            rig.model.delete(mine[3].id); libSpin(4)
            snap("24-arrange")
        }
        st.mode = .timeline; libSpin(4)
    }
    // The MCP guide sheet (owner, 2026-12-09), drawn alone in a window, both tabs. Filled with an invented server.
    do {
        let g = McpGuideState(model: rig.model)
        func draw(_ name: String) {
            let host = NSHostingView(rootView: McpGuideSheet(guide: g, close: {}).background(Color(nsColor: .windowBackgroundColor)))
            let alone = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
            alone.appearance = NSAppearance(named: .aqua); alone.contentView = host; alone.isReleasedWhenClosed = false
            host.frame = NSRect(x: 0, y: 0, width: 460, height: 400); libSpin(6)
            shotWindow(alone, to: dir.appendingPathComponent("\(name)\(suffix).png")); print("wrote \(name)\(suffix).png"); alone.close()
        }
        draw("26-guide-figma")
        g.agent = "VS Code"; draw("27-guide-figma-vscode")
        g.tab = .other; g.name = "Notion"; g.address = "https://mcp.notion.com/mcp"; draw("28-guide-other")
        g.address = "https://x.com/mcp; rm -rf ~"; draw("29-guide-bad-address")
    }
    // The project settings page (PRD 5.18): the title as the name field, the three actions on one row, and what AppKit makes of the About field.
    do {
        rig.model.libraryProject = harbor; st.projectChanged(); st.showProjectSettings(); libSpin(10); snap("17-project-page")
        func texts(_ v: NSView) -> [NSView] { var out: [NSView] = []; if v is NSTextView || v is NSTextField { out.append(v) }; for c in v.subviews { out += texts(c) }; return out }
        for t in texts(w.contentView!.superview!) {
            let kind = t is NSTextView ? "NSTextView" : "NSTextField"
            let editable = (t as? NSTextView)?.isEditable ?? (t as? NSTextField)?.isEditable ?? false
            let s = (t as? NSTextView)?.string ?? (t as? NSTextField)?.stringValue ?? ""
            if editable { print("  editable \(kind) hidden=\(t.isHiddenOrHasHiddenAncestor) frame=\(t.frame) text=\"\(s.prefix(30))\"") }
        }
        // The About field is the NSTextField whose placeholder is "About". Click its middle with a real mouse event, then type through the
        // field editor, as a keyboard does. Nothing is ordered front, so nothing shows on screen.
        let root = w.contentView!.superview!
        let about = texts(root).compactMap { $0 as? NSTextField }.first { ($0.placeholderAttributedString?.string ?? $0.placeholderString) == Words.Library.about }
        if let f = about {
            let inWindow = f.convert(NSPoint(x: f.bounds.midX, y: f.bounds.midY), to: nil)
            print("  about field frame in window: \(f.convert(f.bounds, to: nil)), hit view at its middle: \(String(describing: root.hitTest(root.convert(inWindow, from: nil)).map { String(describing: type(of: $0)) }))")
            func click(_ type: NSEvent.EventType) { if let e = NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } }
            click(.leftMouseDown); click(.leftMouseUp); libSpin(4)
            let editor = w.firstResponder as? NSTextView
            print("  after a click: first responder is a text view: \(editor != nil), its delegate is the About field: \(editor?.delegate === f)")
            editor?.insertText("Guest checkout for first-time buyers.", replacementRange: NSRange(location: NSNotFound, length: 0)); libSpin(4)
            print("  after typing, draft = \"\(st.aboutDraft)\"")
            snap("18-project-page-typed")
        } else { print("  no field with the About placeholder found") }
        st.aboutDraft = ""; st.commitAbout()
        st.leaveProjectSettings(); libSpin(4)
    }
    // The Ask pane (PRD 5.12) in its three looks. The model is a fake transport, so nothing leaves this process.
    do {
        let server = FakeModelServer()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        st.openAsk(); libSpin(10); snap("10-ask-ready-empty")
        let cited = st.shownItems.first?.id ?? 0
        server.chat = FakeModelServer.answer("You settled on the shorter flow in #\(cited), after the second round of feedback.")
        st.ask.question = "Where I decided the direction"; st.ask.submit()
        Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(12); snap("11-ask-answer")
        st.ask.close()
        st.ask.question = "What did we decide about the checkout flow and why did the team"; libSpin(6); snap("12-ask-typing")
        st.ask.question = ""
        st.ask.client = LocalModel(transport: { _, _ in throw LocalModelError.unreachable }); st.ask.runtimeInstalled = { false }
        st.openAsk(); libSpin(10); snap("13-ask-no-model")
        st.pane = .detail; libSpin(4)
    }
    // The Ask pane alone, outside the inspector, at the inspector's width. Tells a drawing problem of the pane from one of the offscreen
    // inspector. Never ordered front, so nothing shows on screen.
    do {
        let server = FakeModelServer()
        st.ask.client = LocalModel(transport: server.transport()); st.ask.runtimeInstalled = { true }
        Task { @MainActor in await st.ask.refresh() }; libSpin(6)
        let host = NSHostingView(rootView: LibraryAskPane(state: st).frame(width: 340, height: 520).background(Color(nsColor: .windowBackgroundColor)))
        let alone = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
        alone.appearance = NSAppearance(named: .aqua); alone.contentView = host; alone.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 340, height: 520); libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("14-ask-alone\(suffix).png")); print("wrote 14-ask-alone\(suffix).png")
        // With text in the field the send button is live. Then the reply, so the conversation layout is seen too.
        server.chat = FakeModelServer.answer("You settled on the shorter flow in #\(st.shownItems.first?.id ?? 0), after the second round of feedback.")
        st.ask.question = "Where did we decide the direction?"; libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("15-ask-alone-typing\(suffix).png")); print("wrote 15-ask-alone-typing\(suffix).png")
        st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("16-ask-alone-answer\(suffix).png")); print("wrote 16-ask-alone-answer\(suffix).png")
        st.ask.close()
        alone.close()
    }
    // Themes while the model groups the items (PRD 5.9), then the proposals. A held fake request keeps the loading picture up while it is drawn.
    do {
        rig.model.libraryProject = harbor; st.projectChanged(); st.pane = .detail
        let server = FakeModelServer(); let gate = Gate(); let inner = server.transport()
        st.ask.client = LocalModel(transport: { path, body in if path == "/api/chat" { await gate.wait() }; return try await inner(path, body) })
        st.ask.runtimeInstalled = { true }
        Task { @MainActor in await st.ask.refresh() }; libSpin(6)
        let ids = st.unplacedItems.map(\.id)
        server.chat = FakeModelServer.answer("{\"themes\":[{\"name\":\"Cutting steps\",\"items\":[\(ids[0]),\(ids[1]),\(ids[2]),\(ids[3])]},{\"name\":\"Plain words\",\"items\":[\(ids[4]),\(ids[5]),\(ids[6])]}]}")
        st.mode = .themes; st.themesOpened(); libSpin(8); snap("19-themes-loading")
        libSpin(12); snap("20-themes-loading-later")
        gate.open(); Task { @MainActor in await st.ask.waitForThemes() }; libSpin(10); snap("21-themes-proposals")
        st.ask.clearSuggestions(); st.mode = .timeline; libSpin(4)
    }
    // Settings as a page of this window, opened the way the menu bar opens it.
    c.showSettings(); libSpin(10)
    print("page after showSettings: \(st.page)")
    for t in every(NSTableView.self, in: w.contentView!) { print("  table rows \(t.numberOfRows), selected \(t.selectedRow)") }
    snap("7-settings-page")
    // Display Off (owner, 2026-12-10): hover only. The demo rests on the pointer over the closed island.
    // The timeline is about 2.4 s: the first shot lands with the keys pressed, the second after it ends.
    rig.model.setDisplay(.off); libSpin(17); snap("7a-settings-display-off-playing"); libSpin(24); snap("7a-settings-display-off"); rig.model.setDisplay(.automatic); libSpin(4)
    // The reminder flow (owner, 2026-12-09): turned on, its hours and weekends rows show. And the folder question after Change.
    rig.model.setReminder(minutes: 60); _ = rig.model.setReminderHours(start: 9, end: 18); libSpin(8); snap("30-settings-reminder-on")
    // The question sits in the Access card, below the fold at the usual height, so this shot uses a tall window.
    rig.model.setReminder(minutes: 0); w.setContentSize(NSSize(width: 1180, height: 1500)); libSpin(8)
    st.settings.pendingMove = URL(fileURLWithPath: "/Users/someone/Documents/Design logs"); libSpin(8); snap("31-settings-folder-question")
    st.settings.pendingMove = nil; w.setContentSize(NSSize(width: 1180, height: 760)); libSpin(6)
    // The page scrolls, so a second picture in a tall window shows every card at once.
    w.setContentSize(NSSize(width: 1180, height: 1500)); libSpin(10); snap("7b-settings-page-tall")
    // The Feedback and About cards sit at the end of the page, below any window this Mac allows. The page alone, in its own offscreen
    // window at the page's width and tall enough for every card, filled in and empty. Never ordered front, so nothing shows on screen.
    do {
        let host = NSHostingView(rootView: SettingsView(state: st.settings).frame(width: 900, height: 2300).background(Color(nsColor: .windowBackgroundColor)))
        let alone = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 2300), styleMask: [.borderless], backing: .buffered, defer: false)
        alone.appearance = NSAppearance(named: .aqua); alone.contentView = host; alone.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 2300); libSpin(8)
        shotWindow(alone, to: dir.appendingPathComponent("7c-settings-alone\(suffix).png")); print("wrote 7c-settings-alone\(suffix).png")
        st.settings.feedbackText = "The Settings page is long. Could Feedback sit higher?"; st.settings.feedbackEmail = "someone@example.com"; libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("7d-settings-feedback-filled\(suffix).png")); print("wrote 7d-settings-feedback-filled\(suffix).png")
        st.settings.feedbackStatus = .failed; libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("7e-settings-feedback-failed\(suffix).png")); print("wrote 7e-settings-feedback-failed\(suffix).png")
        st.settings.feedbackText = ""; st.settings.feedbackEmail = ""; st.settings.feedbackStatus = .idle
        alone.close()
    }
    w.setContentSize(NSSize(width: 1180, height: 760)); libSpin(6)
    // Clicking a project goes back to the project.
    if let table = every(NSTableView.self, in: w.contentView!).first(where: { $0.numberOfRows >= 3 }) {
        table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false); libSpin(6)
        print("page after choosing a project row: \(st.page), project \(String(describing: rig.model.libraryProject))")
    }
    w.close()
}

