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

/// `AnnoteChecks --shots-update <folder>` draws the Settings page once for each state of the Updates row, offscreen, and crops each picture to
/// the bottom of the page where About is. It runs no checks and shows nothing on screen. ASSUMED: like every offscreen shot, close but not exact.
@MainActor func updateShots(into dir: URL) {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    QuietWindows.on = true
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let rig = Rig(); defer { rig.cleanup() }
    let st = SettingsState(model: rig.model, recorder: FakeRecorder())
    let page = URL(string: "https://github.com/kyle-tran-quang/annote/releases/tag/v1.3.0")!
    let pkg = UpdatePackage(url: URL(string: "https://github.com/kyle-tran-quang/annote/releases/download/v1.3.0/Annote-1.3.0.zip")!, bytes: 6_000_000, sha256: String(repeating: "ab", count: 32))
    let home = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-shot-\(UUID().uuidString)/Annote.app")
    try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }
    st.currentVersion = "1.2.0"
    st.updateEnv = UpdateEnvironment(fetch: { _, _ in }, appURL: home, bundleID: "com.annote.app", pid: 1, workRoot: home.deletingLastPathComponent(), quit: {}, startSwap: { _, _, _, _, _, _ in })
    func draw(_ name: String, dark: Bool = false) {
        let host = NSHostingView(rootView: SettingsView(state: st).frame(width: 900, height: 2300).background(Color(nsColor: .windowBackgroundColor)))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 2300), styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host; w.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 2300); libSpin(6)
        guard let frame = w.contentView?.superview else { return }
        frame.layoutSubtreeIfNeeded()
        guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        // The page is drawn from the top, so About is the last card. Find it by scanning up from the bottom for the first non-background row.
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: dir.appendingPathComponent("\(name).png")); print("wrote \(name).png") }
    }
    st.update = .upToDate; draw("u1-up-to-date")
    st.update = .available(version: "1.3.0", page: page, package: pkg); draw("u2-available-update")
    st.update = .available(version: "1.3.0", page: page, package: pkg); st.updateStage = .preparing; draw("u3-downloading")
    st.updateStage = .ready(version: "1.3.0"); draw("u4-ready")
    st.updateStage = .restarting; draw("u5-restarting")
    st.updateStage = .failed; draw("u6-failed")
    st.updateStage = .idle; st.updateEnv.appURL = URL(fileURLWithPath: "/Volumes/Annote 1.2.0/Annote.app"); draw("u7-download-only")
    st.updateEnv.appURL = home; st.updateStage = .ready(version: "1.3.0"); draw("u8-ready-dark", dark: true)
}

/// `AnnoteChecks --shots-backdrops <folder>` writes one picture per backdrop (a screenshot-like picture on it, with the default sliders) and
/// a contact sheet of all of them. It is the only way to judge how the backdrops LOOK: the checks hold their numbers, not their taste.
/// Same renderer as the editor and the saved file. Shows nothing on screen.
@MainActor func backdropShots(into dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // A believable screenshot: a pale app window with a toolbar, a sidebar and a few lines. Never a real one.
    func screenshot(w: Int, h: Int, dark: Bool) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func fill(_ gray: CGFloat, _ r: CGRect) { ctx.setFillColor(CGColor(gray: gray, alpha: 1)); ctx.fill(r) }
        let bg: CGFloat = dark ? 0.13 : 0.985, side: CGFloat = dark ? 0.10 : 0.94, bar: CGFloat = dark ? 0.17 : 0.96, ink: CGFloat = dark ? 0.78 : 0.18, soft: CGFloat = dark ? 0.30 : 0.86
        fill(bg, CGRect(x: 0, y: 0, width: w, height: h))
        fill(side, CGRect(x: 0, y: 0, width: w / 5, height: h))
        fill(bar, CGRect(x: 0, y: h - 44, width: w, height: 44))
        for (i, c) in [CGColor(red: 1, green: 0.37, blue: 0.34, alpha: 1), CGColor(red: 1, green: 0.74, blue: 0.18, alpha: 1), CGColor(red: 0.16, green: 0.79, blue: 0.25, alpha: 1)].enumerated() {
            ctx.setFillColor(c); ctx.fillEllipse(in: CGRect(x: 16 + i * 22, y: h - 30, width: 12, height: 12))
        }
        for (i, wd) in [0.5, 0.36, 0.44, 0.3].enumerated() { fill(i == 0 ? ink : soft, CGRect(x: w / 5 + 36, y: h - 110 - i * 44, width: Int(Double(w) * wd * 0.8), height: i == 0 ? 16 : 10)) }
        fill(soft, CGRect(x: w / 5 + 36, y: 40, width: Int(Double(w) * 0.5), height: h / 3))
        for i in 0..<5 { fill(soft, CGRect(x: 18, y: h - 90 - i * 30, width: w / 5 - 36, height: 9)) }
        return ctx.makeImage()!
    }
    let size = CGSize(width: 960, height: 600)
    var tiles: [(String, CGImage)] = []
    for preset in PictureBackground.Preset.allCases {
        var style = PictureStyle(); style.background = .preset(preset); style.size = .wide
        let dark = !preset.backdrop.isLight
        // A light screenshot on a dark backdrop is the common case, and the hardest to make look right, so both are drawn on every backdrop.
        for (tag, d) in [("light", false), ("dark", true)] where !(dark && d) || tag == "dark" {
            guard let img = PictureRenderer.render(source: screenshot(w: 960, h: 600, dark: d), trueSize: size, style: style, scale: 0.5) else { continue }
            tiles.append(("\(preset.rawValue)-\(tag)", img))
            if let png = PictureRenderer.png(img) { try? png.write(to: dir.appendingPathComponent("backdrop-\(preset.rawValue)-\(tag).png")) }
        }
    }
    // The contact sheet: four columns, in the order the grid shows them.
    let cols = 4, cw = tiles.map { $0.1.width }.max() ?? 1, ch = tiles.map { $0.1.height }.max() ?? 1, gap = 14
    let rows = (tiles.count + cols - 1) / cols
    let sw = cols * cw + (cols + 1) * gap, sh = rows * ch + (rows + 1) * gap
    if let ctx = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0, space: PictureRenderer.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: sw, height: sh))
        for (i, t) in tiles.enumerated() {
            let c = i % cols, r = i / cols
            ctx.draw(t.1, in: CGRect(x: gap + c * (cw + gap), y: sh - (gap + (r + 1) * ch + r * gap), width: t.1.width, height: t.1.height))
        }
        if let img = ctx.makeImage(), let png = PictureRenderer.png(img) { try? png.write(to: dir.appendingPathComponent("backdrops-sheet.png")); print("wrote backdrops-sheet.png (\(tiles.map(\.0).joined(separator: ", ")))") }
    }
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

/// The first-run window in its looks: the welcome, the permissions step (asking, then after Allow), the try-it step, the try-it step when the
/// shortcut could not be registered, and the shortcut notice window.
@MainActor func firstRunShots(into dir: URL) {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    /// `sources` sets what the model step finds: nothing at all, Apple off with Ollama missing, Ollama running with no model, or a ready one.
    enum Sources { case none, appleOff, noModel, ready }
    func scene(_ name: String, step: FirstRun.Step, shortcutTaken: Bool = false, asked: Bool = false, sources: Sources = .none) {
        // An empty vault with the fake services, so the model is what a first launch has. `Rig` has no window of its own.
        let rig = Rig(); defer { rig.cleanup() }
        rig.cap.hasPermission = step != .allow          // the allow step is only ever shown while Screen Recording is off
        var model = rig.model
        if shortcutTaken {
            rig.keys.refuse = .taken
            model = AppModel(vault: Vault(root: rig.root), clipboard: rig.clip, front: rig.front, capture: rig.cap, hotkeys: rig.keys, systemShortcuts: rig.sys, corners: rig.corners, scheduler: rig.sched, defaults: rig.defaults)
            model.voiceAccess = rig.voice
            model.start()
        }
        // The model step looks at the hub, which starts with every source absent under the checks. A scripted one gives each state.
        let hub = model.models
        switch sources {
        case .none: break
        case .appleOff: hub.apple = AppleModel(reader: { .notEnabled })
        case .noModel:
            let server = FakeModelServer(); server.tags = .success(#"{"models":[]}"#); server.plug(into: hub)
        case .ready:
            let server = FakeModelServer(); server.plug(into: hub)
        }
        let c = FirstRunWindowController(model: model, step: step, openSettings: {})
        c.mediaBundle = posterOnlyBundle() ?? .main
        if asked { c.flow.allow() }          // asks the fake capture once, so the button now opens System Settings
        if step == .model { Task { @MainActor in await c.flow.modelStepOpened() }; libSpin(6) }
        c.show()
        guard let w = NSApp.windows.last(where: { $0.contentViewController is NSHostingController<FirstRunView> }) else { print("no window for \(name)"); return }
        w.appearance = NSAppearance(named: .aqua)
        libSpin(6); shotWindow(w, to: dir.appendingPathComponent("\(name).png")); print("wrote \(name).png")
        w.close()
    }
    // An offscreen window does not draw the video layer, so this shows the poster and the words. The video itself is not looked at here.
    scene("first-run-0-welcome", step: .welcome)
    scene("first-run-1a-allow", step: .allow)
    scene("first-run-1b-allow-asked", step: .allow, asked: true)
    scene("first-run-1c-model-apple-off", step: .model, sources: .appleOff)
    scene("first-run-1d-model-none", step: .model)
    scene("first-run-1e-model-no-model-installed", step: .model, sources: .noModel)
    scene("first-run-2-try", step: .tryIt)
    scene("first-run-3-try-shortcut-taken", step: .tryIt, shortcutTaken: true)
    // The shortcut notice: the macOS case, which has the longest text.
    do {
        let rig = Rig(); defer { rig.cleanup() }
        let n = ShortcutNoticeController(model: rig.model, openSettings: {})
        n.show(.macOS("the next input source"))
        if let w = n.window { w.appearance = NSAppearance(named: .aqua); libSpin(6); shotWindow(w, to: dir.appendingPathComponent("shortcut-notice.png")); print("wrote shortcut-notice.png"); n.hide() }
    }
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
    // Names read from the pictures (owner, 2026-12-18): real screenshots get Annote's own title, then the namer runs against a scripted model.
    do {
        for k in 0..<3 { _ = try? rig.model.vault.add(kind: .image, title: "Screenshot of Brave Browser", props: Props(app: "Brave Browser", window: "Feedback Details - SAP", size: "1440 x 900"), image: art(hue: 0.15 * Double(k + 2), w: 960, h: 600), note: k == 1 ? "Kept this one for the tone" : "", project: harbor, created: LibRig.now.addingTimeInterval(Double(-k) * 600)) }
        rig.model.reload(); st.projectChanged()
        let srv = FakeModelServer(); srv.plug(into: rig.model.models)
        srv.chat = FakeModelServer.answer("Feedback details from Sushmita")
        st.ask.pictures.read = { _ in "Feedback Details / Sushmita Kari / Continuous Feedback / Feedback from Sushmita on contributions" }
        Task { @MainActor in await st.ask.refresh() }; libSpin(8)
        st.namer.start(st.scopeItems); Task { @MainActor in await st.namer.waitForRun() }; libSpin(14)
        snap("1b-project-closeup-named")
        st.setStop(.medium); snap("1c-project-medium-named"); st.setStop(.closeUp)
        st.namer.close()
    }
    // Picked items and the bar (owner, 2026-12-18): Cmd-click, then Shift-click for a range, at two zooms.
    do {
        let order = LibraryGrouping(now: rig.model.now()).groups(st.shownItems, by: st.stop.by).flatMap { $0.items.map(\.id) }
        if order.count >= 5 {
            var keys: NSEvent.ModifierFlags = [.command]; st.modifiers = { keys }
            st.tileClicked(order[0]); keys = [.shift]; st.tileClicked(order[2]); keys = [.command]; st.tileClicked(order[4])
            snap("1d-project-closeup-picked")
            st.setStop(.medium); snap("1e-project-medium-picked"); st.setStop(.closeUp)
            st.clearPicks(); st.modifiers = { NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags }
        }
    }
    st.setStop(.bigPicture); snap("2-project-bigpicture")
    st.setStop(.closeUp)
    rig.model.libraryProject = nil; st.projectChanged(); snap("3-all-projects")
    rig.model.libraryProject = harbor; st.projectChanged()
    if let first = st.shownItems.first { st.selectedID = first.id }; snap("4-project-selected")
    // The item page (full window, carousel along the bottom, details on the right).
    if let item = st.shownItems.first(where: { $0.kind == .frame }) ?? st.shownItems.first {
        st.open(item: item.id); snap("11-item-page")
        // The note's text box, opened, with two lines in it.
        st.beginNote(item.id); libSpin(8); st.noteDraft = (item.hasNote ? item.note : "Kept the old name") + "\nUntil the team agrees on the new one."; libSpin(8); snap("11b-item-page-note-open")
        st.cancelNote(); st.closeItem()
    }
    // The picture editor (PRD 5.24): the quiet column's pencil opens it, and the page shows the picture on its backdrop.
    if let item = st.shownItems.first(where: { $0.kind == .frame && $0.hasNote }) ?? st.shownItems.first(where: { $0.kind == .frame }) {
        let saved = rig.model.defaults.data(forKey: PictureStyle.defaultsKey)
        defer { if let saved { rig.model.defaults.set(saved, forKey: PictureStyle.defaultsKey) } else { rig.model.defaults.removeObject(forKey: PictureStyle.defaultsKey) } }
        func settle() { for _ in 0..<40 { libSpin(1); if st.editor?.preview != nil { break } }; libSpin(6) }
        st.open(item: item.id); st.beginEditing(item.id); settle(); snap("12-editor")
        for (n, bg) in [("fog", PictureBackground.Preset.fog), ("sand", .sand), ("midnight", .midnight)] {
            st.editor?.style.background = .preset(bg); st.editor?.style.padding = n == "sand" ? 55 : 40; st.editor?.style.size = n == "midnight" ? .wide : .auto; settle(); snap("12-editor-\(n)")
        }
        // The Save pill, at the size it has in the column. A Menu is not drawn offscreen, so this hosts the column in render mode.
        if let ed = st.editor {
            let host = NSHostingView(rootView: PictureEditorPanel(state: st, editor: ed).environment(\.isRendering, true).frame(width: 380, height: 980).background(Color(nsColor: .windowBackgroundColor)))
            let ew = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 980), styleMask: [.titled], backing: .buffered, defer: false)
            ew.appearance = NSAppearance(named: .aqua); ew.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: 380, height: 980); libSpin(8)
            shotWindow(ew, to: dir.appendingPathComponent("12-editor-column\(suffix).png")); print("wrote 12-editor-column\(suffix).png")
            // The real path to the second state: a Save into the note sets hasEdit, which adds the Use original icon beside the pill.
            ed.putInNote = { _, _ in true }
            var done = false
            Task { @MainActor in _ = await ed.saveToNote(); done = true }
            for _ in 0..<200 where !done { libSpin(1) }
            libSpin(4)
            shotWindow(ew, to: dir.appendingPathComponent("12-editor-column-original\(suffix).png")); print("wrote 12-editor-column-original\(suffix).png")
            ew.close()
        }
        st.endEditing(); st.closeItem()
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
        server.plug(into: rig.model.models)
        st.openAsk(); libSpin(10); snap("10-ask-ready-empty")
        let cited = st.shownItems.first?.id ?? 0
        server.chat = FakeModelServer.answer("You settled on the shorter flow in #\(cited), after the second round of feedback.")
        st.ask.question = "Where I decided the direction"; st.ask.submit()
        Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(12); snap("11-ask-answer")
        st.ask.close()
        st.ask.question = "What did we decide about the checkout flow and why did the team"; libSpin(6); snap("12-ask-typing")
        st.ask.question = ""
        // The welcome list (owner, 2026-12-17). Apple off and Ollama missing: the usual first look. Then Apple ready alongside a stopped
        // Ollama and a saved Other server that does not answer: the longest the list gets.
        rig.model.models.apple = AppleModel(reader: { .notEnabled })
        unplug(rig.model.models)
        st.openAsk(); libSpin(10); snap("13-ask-no-model")
        unplug(rig.model.models, installed: true)
        _ = rig.model.models.setServerPort("1234")
        rig.model.models.apple = AppleModel(reader: { .ready(contextTokens: 8192) })
        rig.model.models.choose(.server)
        Task { @MainActor in await st.ask.refresh() }; libSpin(10); snap("13b-ask-three-rows")
        rig.model.models.choose(.automatic)
        st.pane = .detail; libSpin(4)
    }
    // The Ask pane alone, outside the inspector, at the inspector's width. Tells a drawing problem of the pane from one of the offscreen
    // inspector. Never ordered front, so nothing shows on screen.
    do {
        let server = FakeModelServer()
        server.plug(into: rig.model.models)
        Task { @MainActor in await st.ask.refresh() }; libSpin(6)
        let host = NSHostingView(rootView: LibraryAskPane(state: st).frame(width: 340, height: 520).background(Color(nsColor: .windowBackgroundColor)))
        let alone = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
        alone.appearance = NSAppearance(named: .aqua); alone.contentView = host; alone.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 340, height: 520); libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("14-ask-alone\(suffix).png")); print("wrote 14-ask-alone\(suffix).png")
        // The chat in its states: a request and its story, a rewrite, a question being typed, and one still being answered.
        let ids = st.shownItems.map(\.id)
        let a1 = ids.first ?? 0, a2 = ids.dropFirst().first ?? a1, a3 = ids.dropFirst(2).first ?? a1
        server.chat = FakeModelServer.answer("You spent the morning in Brave Browser reading feedback on your work in SAP SuccessFactors (#\(a1), #\(a2)), including Ester's note on the M-GRAT collaboration, which you captioned yourself. Cindy and Sushmita both wrote about the watsonx challenge (#\(a3)). Entries #\(a2) and #\(a3) have no note.")
        st.ask.question = "Tell the story of this project"; libSpin(6)
        shotWindow(alone, to: dir.appendingPathComponent("15-ask-alone-typing\(suffix).png")); print("wrote 15-ask-alone-typing\(suffix).png")
        st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("16-ask-alone-answer\(suffix).png")); print("wrote 16-ask-alone-answer\(suffix).png")
        server.chat = FakeModelServer.answer("You read feedback from colleagues in Brave Browser. Two of the entries have no note.\nEntries: #\(a1), #\(a2), #\(a3)")
        st.ask.question = "make it shorter"; st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("17-ask-alone-followup\(suffix).png")); print("wrote 17-ask-alone-followup\(suffix).png")
        // The buttons under the newest answer, and the request that code answers.
        st.ask.newChat()
        server.chat = FakeModelServer.answer("You read feedback from colleagues in Brave Browser and kept your own caption on one of them. Two of the entries have no note, so the log says what they show and not why you saved them.\nEntries: #\(a1), #\(a2), #\(a3)")
        st.ask.question = "Tell the story of this project"; st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("18-ask-alone-buttons\(suffix).png")); print("wrote 18-ask-alone-buttons\(suffix).png")
        st.ask.question = "Which items have no note"; st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("18b-ask-alone-no-note\(suffix).png")); print("wrote 18b-ask-alone-no-note\(suffix).png")
        // Chosen items (owner, 2026-12-18): the chip above the field with the suggestions for them, then a question with its small pictures.
        st.ask.newChat()
        st.ask.setSubject([a1, a2, a3]); libSpin(8)
        shotWindow(alone, to: dir.appendingPathComponent("21-ask-alone-chosen\(suffix).png")); print("wrote 21-ask-alone-chosen\(suffix).png")
        server.chat = FakeModelServer.answer("All three are feedback from colleagues in Brave Browser, and none of them says why you kept it.\nEntries: #\(a1), #\(a2), #\(a3)")
        st.ask.question = "What do these have in common"; st.ask.submit(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("22-ask-alone-chosen-answer\(suffix).png")); print("wrote 22-ask-alone-chosen-answer\(suffix).png")
        // The chain: open and moving while the model works, then one quiet line under the answer, then opened.
        st.ask.newChat()
        let hold = Gate()
        let heldModel = LocalModel(transport: { path, _ in
            if path == "/api/tags" { return Data(#"{"models":[{"name":"qwen3.5:4b","size":1}]}"#.utf8) }
            await hold.wait(); return Data(#"{"message":{"role":"assistant","content":"You read feedback from colleagues in Brave Browser.\nEntries: #\#(a1), #\#(a2)"}}"#.utf8) })
        st.model.models.ollama = heldModel; st.model.models.askOllama = heldModel
        st.ask.question = "Tell the story of this project"; st.ask.submit(); libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("19-ask-alone-working\(suffix).png")); print("wrote 19-ask-alone-working\(suffix).png")
        hold.open(); Task { @MainActor in await st.ask.waitForAnswer() }; libSpin(10)
        shotWindow(alone, to: dir.appendingPathComponent("20-ask-alone-worked\(suffix).png")); print("wrote 20-ask-alone-worked\(suffix).png")
        st.ask.close()
        alone.close()
    }
    // Themes (PRD 5.9): worked out from the items, no model. The names are printed so a person can judge them (invented fixture data only).
    do {
        rig.model.libraryProject = harbor; st.projectChanged(); st.pane = .detail
        st.mode = .themes; libSpin(8); snap("19-themes")
        print("themes on the fixture: \(st.themes.map { ($0.isOther ? "(other)" : $0.name) + " \($0.items.count)" })")
        // The canvas in the reference's three looks: the whole project, close up on one theme, and the pointer on one item.
        // Reduce Motion and quiet mode make the pill's stops jump, so a shot is taken after the jump and not mid-way.
        let canvas = st.canvas
        let bigScale = canvas.view.scale
        if let c = canvas.layout.clusters.first, let first = c.cards.first {
            st.setThemeStop(.closeUp); libSpin(4); snap("19a-themes-closeup")
            // The view that shows the first item's theme centred, at the close-up scale, with the pointer on that item.
            canvas.focus = .item(first.id); libSpin(4); snap("19b-themes-hover")
            canvas.focus = .none
            // The pointer on one item with the whole canvas in view: the lines reach across themes to the items of its kind.
            // An Image item: Frames all sit in one theme on this fixture, so a Frame has nothing of its kind in another theme to reach.
            let imageID = st.scopeItems.first { $0.kind == .image }?.id ?? first.id
            // Small: the lines are allowed. Big picture: the same pointer draws none (owner, 2026-12-12), so the render proves the rule.
            st.setThemeStop(.small); libSpin(4)
            // The view centred on the hovered card, so the card and the lines to it are in the picture together.
            if let hovered = canvas.layout.card(imageID) { canvas.animate(to: canvas.stopView(2, centre: hovered.center)) }
            canvas.focus = .item(imageID); libSpin(4); snap("19f-themes-hover-small")
            st.setThemeStop(.bigPicture); libSpin(4); canvas.focus = .item(imageID); libSpin(4); snap("19g-themes-hover-bigpicture"); canvas.focus = .none
            st.setThemeStop(.medium); libSpin(4); snap("19d-themes-medium")
            st.setThemeStop(.closeUp); libSpin(30); snap("19e-themes-closeup-settled")
            st.setThemeStop(.small); libSpin(4); snap("19c-themes-small")
        }
        st.setThemeStop(.bigPicture); libSpin(4)
        // What the hover lines would join, read from the data so a person can judge them (invented fixture data only).
        let rel = canvas.relations(for: st.scopeItems)
        let byItem = Dictionary(st.scopeItems.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func label(_ id: Int) -> String { let it = byItem[id]!; return "#\(id) \(it.kind.rawValue) [\(canvas.layout.owner[id] ?? "-")] \"\(it.hasNote ? String(it.note.prefix(34)) : it.title)\"" }
        var degrees: [Int] = []
        for it in st.scopeItems.sorted(by: { $0.id < $1.id }) { degrees.append(rel.related(to: it.id).count) }
        print("related: lines per item \(Dictionary(grouping: degrees, by: { $0 }).map { "\($0.key):\($0.value.count)" }.sorted().joined(separator: " "))")
        for it in st.scopeItems.sorted(by: { $0.id < $1.id }).filter({ !rel.related(to: $0.id).isEmpty }).prefix(8) {
            print("  \(label(it.id))"); for o in rel.related(to: it.id) { print("      -> \(label(o))   because: \(rel.why(it.id, o).joined(separator: ", "))") }
        }
        print("themes canvas: scale \(String(format: "%.3f", bigScale)), \(canvas.layout.clusters.count) clusters, bounds \(canvas.layout.bounds.integral)")
        st.mode = .timeline; libSpin(4)
    }
    // Settings as a page of this window, opened the way the menu bar opens it.
    c.showSettings(); libSpin(10)
    print("page after showSettings: \(st.page)")
    for t in every(NSTableView.self, in: w.contentView!) { print("  table rows \(t.numberOfRows), selected \(t.selectedRow)") }
    snap("7-settings-page")
    // Display Off (owner, 2026-12-10): hover only. The demo rests on the pointer over the closed island.
    // The timeline is about 2.4 s: the first shot lands with the keys pressed, the second after it ends.
    rig.model.setDisplay(.off); libSpin(17); snap("7a-settings-display-off-playing"); libSpin(24); snap("7a-settings-display-off"); rig.model.setDisplay(.automatic); libSpin(4)
    // The nudge switched on (PRD 5.20). And the folder question after Change.
    rig.model.setNudge(true); libSpin(8); snap("30-settings-nudge-on")
    // The question sits in the Access card, below the fold at the usual height, so this shot uses a tall window.
    rig.model.setNudge(false); w.setContentSize(NSSize(width: 1180, height: 1500)); libSpin(8)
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
        // The Autohide row is drawn only on a screen with no notch, and this Mac has one, so the page is drawn once more as a notchless Mac shows it.
        SettingsLogic.simulatedNotch = false; defer { SettingsLogic.simulatedNotch = nil }
        let bare = NSHostingView(rootView: SettingsView(state: st.settings).frame(width: 900, height: 1500).background(Color(nsColor: .windowBackgroundColor)))
        let bareWin = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 1500), styleMask: [.borderless], backing: .buffered, defer: false)
        bareWin.appearance = NSAppearance(named: .aqua); bareWin.contentView = bare; bareWin.isReleasedWhenClosed = false
        bare.frame = NSRect(x: 0, y: 0, width: 900, height: 1500); libSpin(8)
        shotWindow(bareWin, to: dir.appendingPathComponent("7f-settings-autohide\(suffix).png")); print("wrote 7f-settings-autohide\(suffix).png")
        SettingsLogic.simulatedNotch = nil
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

