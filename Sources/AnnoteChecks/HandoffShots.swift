import AppKit
import SwiftUI
import AnnoteCore
@testable import AnnoteApp

// `AnnoteChecks --shots-handoff <folder>` draws a project's page, with Hand off as its last section, in each state, with invented data.
// It runs no checks. Offscreen, like `--shots`: no window is ever ordered front, and every system call on the controller is a fake.

/// The page hosted alone, never ordered front. The window is tall enough for every section to show at once.
@MainActor private func hostPage(_ st: LibraryState, width: CGFloat = 760, height: CGFloat = 1300) -> (host: NSView, window: NSWindow) {
    let host = NSHostingView(rootView: LibraryProjectSettings(state: st).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .aqua); w.contentView = host; w.isReleasedWhenClosed = false
    host.frame = NSRect(x: 0, y: 0, width: width, height: height); libSpin(8)
    return (host, w)
}

@MainActor private func segmentedControls(_ v: NSView) -> [NSSegmentedControl] { (v as? NSSegmentedControl).map { [$0] } ?? v.subviews.flatMap(segmentedControls) }

@MainActor func handoffShots(into dir: URL) {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let targets = HandoffTargets(defaults: rig.model.defaults)

    func open() -> LibraryState {
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = harbor; st.projectChanged(); st.showProjectSettings()
        st.handoff?.reveal = { _ in }; st.handoff?.openIn = { _, _ in nil }; st.handoff?.pickApp = { nil }
        return st
    }
    func draw(_ name: String, _ st: LibraryState) {
        let (host, w) = hostPage(st)
        for c in segmentedControls(host) { print("  \(name): segmented control width \(Int(c.frame.width)) of \(Int(host.frame.width)), enabled per segment: \((0..<c.segmentCount).map { c.isEnabled(forSegment: $0) })") }
        shotWindow(w, to: dir.appendingPathComponent("\(name).png")); print("wrote \(name).png")
        w.close()
    }

    draw("h1-no-apps", open())
    for p in ["Utilities/Terminal", "TextEdit", "Notes"] { targets.add(URL(fileURLWithPath: "/System/Applications/\(p).app")) }
    targets.select(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    let st = open()
    draw("h2-default", st)
    st.handoff?.choose(.thisWeek); draw("h3-this-week", st)
    st.handoff?.choose(.everything)
    st.handoff?.copyPrompt(); draw("h4-prompt-copied", st)
    Task { @MainActor in await st.handoff?.send() }; libSpin(8); draw("h5-sent", st)
    for n in ["Calculator", "Calendar", "Mail", "Maps"] { targets.add(URL(fileURLWithPath: "/System/Applications/\(n).app")) }
    draw("h6-many-apps", open())
    st.handoff?.openIn = { _, _ in NSError(domain: "x", code: 1) }
    Task { @MainActor in await st.handoff?.send() }; libSpin(8); draw("h7-error", st)
    // A project with nothing saved: the section says so and offers nothing.
    let studio = rig.model.projects.first { $0.name == "Studio" }!.id
    let empty = LibraryState(model: rig.model); rig.model.libraryProject = studio; empty.projectChanged(); empty.showProjectSettings()
    draw("h8-empty-project", empty)
}

// MARK: - Checks for the Hand off section and its entry point

/// Drives the real page in an offscreen window, never ordered front. Synchronous like the other window checks.
@MainActor func handoffSheetChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let studio = rig.model.projects.first { $0.name == "Studio" }!.id
    let targets = HandoffTargets(defaults: rig.model.defaults)

    func page(_ project: String) -> LibraryState {
        let st = LibraryState(model: rig.model)
        rig.model.libraryProject = project; st.projectChanged(); st.showProjectSettings()
        st.handoff?.reveal = { _ in }; st.handoff?.openIn = { _, _ in nil }; st.handoff?.pickApp = { nil }
        return st
    }

    let (h0v, h0w) = hostPage(page(harbor)); let h0 = h0v.fittingSize.height; h0w.close()   // no app yet

    // ---- where it lives ----
    let st = page(harbor)
    libCheck("hand off page: a project with items gets a Hand off on its page", st.page == .project && st.handoff?.projectID == harbor)
    let (host, win) = hostPage(st)
    let sc = segmentedControls(host).first
    libCheck("hand off page: What to share is one native segmented control with three segments", segmentedControls(host).count == 1 && sc?.segmentCount == 3, "\(segmentedControls(host).count)")
    let enabled = sc.map { (0..<$0.segmentCount).map($0.isEnabled(forSegment:)) }
    // Harbor has items and a week but no story, so Story is the one segment with nothing in it.
    libCheck("hand off page: a scope with nothing in it is greyed, the others are live", enabled == [true, true, false], "\(String(describing: enabled))")
    libCheck("hand off page: the chosen scope is the selected segment", sc?.selectedSegment == 0)
    libCheck("hand off page: the control fills its row, not the width of its labels", (sc?.frame.width ?? 0) > 400, "\(sc?.frame.width ?? 0)")
    st.handoff?.choose(.thisWeek)
    let (host2, win2) = hostPage(st)
    libCheck("hand off page: a scope chosen in the controller is the selected segment", segmentedControls(host2).first?.selectedSegment == 1)
    win2.close()
    st.handoff?.choose(.story)
    libCheck("hand off page: Story with nothing in it cannot be chosen", st.handoff?.scope == .thisWeek)

    // ---- the entry point ----
    let all = LibraryState(model: rig.model)
    rig.model.libraryProject = nil; all.projectChanged()
    rig.model.setActive(harbor)
    libCheck("hand off page: none on All projects, though a project is active and has items", all.handoff == nil && !all.canHandOff && rig.model.activeProject == harbor)
    all.showProjectSettings()
    libCheck("hand off page: the page does not open without a project", all.page != .project && all.handoff == nil)
    let empty = page(studio)
    libCheck("hand off page: a project with nothing saved has no Hand off", empty.handoff == nil && !empty.canHandOff)
    st.leaveProjectSettings()
    libCheck("hand off page: leaving the page drops it, so the next visit starts fresh", st.handoff == nil)
    rig.model.libraryProject = harbor; st.projectChanged(); st.showProjectSettings()
    libCheck("hand off page: coming back starts on Everything", st.handoff?.scope == .everything)

    // ---- the instruction shown is the instruction copied ----
    for scope in [HandoffScope.everything, .thisWeek] {
        let p = page(harbor)
        p.handoff?.choose(scope)
        let shown = p.handoff?.promptPreview ?? ""
        p.handoff?.copyPrompt()
        libCheck("hand off page: the instruction shown for \(scope) is the one copied", rig.clip.text == shown && shown.contains("HANDOFF.md") && shown.count < HandoffBuilder.promptMax, "\(shown.count)")
    }

    // ---- height: apps are one pop-up, so six more cannot grow the page. (With none at all the page is taller, by the hint under Send to.) ----
    targets.add(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    let (h1v, h1w) = hostPage(page(harbor)); let h1 = h1v.fittingSize.height; h1w.close()
    for p in ["TextEdit", "Notes", "Calculator", "Calendar", "Mail", "Maps"] { targets.add(URL(fileURLWithPath: "/System/Applications/\(p).app")) }
    let (h7v, h7w) = hostPage(page(harbor)); let h7 = h7v.fittingSize.height; h7w.close()
    libCheck("hand off page: the same height with one app and with seven", h1 == h7, "\(h1) vs \(h7)")
    libCheck("hand off page: with no app the hint under Send to makes it taller, and only by that line", h0 > h1 && h0 - h1 < 40, "\(h0) vs \(h1)")

    // ---- failures are red, notices are not ----
    let e = page(harbor)
    libCheck("hand off page: a plain notice is not an error", { e.handoff?.addApp(); return e.handoff?.statusIsError == false }())
    e.handoff?.openIn = { _, _ in NSError(domain: "x", code: 1) }
    var failed = false
    let done = DispatchSemaphore(value: 0)
    Task { @MainActor in await e.handoff?.send(); failed = e.handoff?.statusIsError == true; done.signal() }
    for _ in 0..<40 where done.wait(timeout: .now()) != .success { libSpin(1) }
    libCheck("hand off page: an app that cannot open is drawn as an error", failed && e.handoff?.status == Words.Library.appGone, e.handoff?.status ?? "nil")

    win.close()
}
