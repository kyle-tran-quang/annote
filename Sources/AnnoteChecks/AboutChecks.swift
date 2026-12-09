import AppKit
import AnnoteCore
@testable import AnnoteApp

// Checks for the project's About text (PRD 5.14): storage, a rename that must not lose it, Hand off, and the Library's draft.
// Invented content only. Every check is meant to be able to fail: the rename, cross-project and debounce checks each fail on the
// obvious wrong implementation (rewrite project.json whole, write to the project in view, save on every key press).

@MainActor func aboutChecks() {
    let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    func projectJSON(_ rig: LibRig, _ id: String) -> [String: Any] {
        let url = rig.root.appendingPathComponent(id).appendingPathComponent("project.json")
        return ((try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] ?? [:]
    }
    func harborID(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Harbor" }!.id }

    // ---- storage: a round trip through a fresh Vault ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig)
        let text = "Checkout for guests.\nWho: first-time buyers: \"fast\" matters --- not accounts.\nCafé, naïve, 日本語 / path\\slash"
        try? rig.vault.setAbout(h, "  \n" + text + "\n  ")
        let fresh = Vault(root: rig.root); try? fresh.reload()
        libCheck("about: a multi-line text with quotes, a colon, dashes and non-ASCII comes back exactly, trimmed, with its line breaks", fresh.projects.first { $0.id == h }?.about == text, "\(String(describing: fresh.projects.first { $0.id == h }?.about))")
        libCheck("about: the file keeps its name and version", projectJSON(rig, h)["name"] as? String == "Harbor" && projectJSON(rig, h)["version"] as? Int == 1)

        // ---- a rename must keep About. Today's renameProject rewrote the file with only version and name, so this fails on the old code ----
        rig.model.libraryProject = h
        let activeBefore = rig.model.activeProject
        rig.model.setActive(h); rig.model.renameActive("Harbor North")
        let hn = "harbor-north"
        libCheck("about: a rename keeps the About text", rig.model.about(of: hn) == text, rig.model.about(of: hn))
        libCheck("about: a rename changes the name", rig.model.name(of: hn) == "Harbor North")
        let afterFresh = Vault(root: rig.root); try? afterFresh.reload()
        libCheck("about: the rename and About are both on disk, read by a fresh Vault", afterFresh.projects.first { $0.id == hn }.map { $0.name == "Harbor North" && $0.about == text } ?? false)
        rig.model.setActive(activeBefore)

        // ---- an empty text removes the key, and a whitespace-only text is empty ----
        try? rig.vault.setAbout(h, " \n\t ")
        libCheck("about: an empty text removes the key, so the file is as it was before About existed", projectJSON(rig, h)["about"] == nil)
    }

    // ---- keys written by something else stay, and the version is not changed ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h0 = harborID(rig)
        let url0 = rig.root.appendingPathComponent(h0).appendingPathComponent("project.json")
        try? #"{"name":"Harbor","version":3,"colour":"teal"}"#.data(using: .utf8)!.write(to: url0)
        try? rig.vault.reload()
        try? rig.vault.setAbout(h0, "Notes for the team")
        // The rename moves the folder (PRD 5.18), so from here the project has a new id and its file is under it.
        let h = (try? rig.vault.renameProject(h0, to: "Harbor 2")) ?? h0
        let url = rig.root.appendingPathComponent(h).appendingPathComponent("project.json")
        let o = projectJSON(rig, h)
        libCheck("about: the rename moved the folder", h == "harbor-2" && !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent(h0).path), h)
        libCheck("about: a key it does not know and the version 3 survive setAbout and a rename", o["colour"] as? String == "teal" && o["version"] as? Int == 3 && o["about"] as? String == "Notes for the team" && o["name"] as? String == "Harbor 2", "\(o)")

        // A project.json from before About: no key means empty. A value that is not text means empty too.
        try? #"{"name":"Harbor","version":1,"about":5}"#.data(using: .utf8)!.write(to: url)
        try? rig.vault.reload()
        libCheck("about: a project.json with no About, or with a value that is not text, reads as empty", rig.vault.projects.first { $0.id == h }?.about == "")

        // ---- errors write nothing ----
        try? rig.vault.setAbout("no-such-project", "x")
        libCheck("about: an unknown project creates no folder and no file", !FileManager.default.fileExists(atPath: rig.root.appendingPathComponent("no-such-project").path))
        try? "{ not json".data(using: .utf8)!.write(to: url)
        let before = try? Data(contentsOf: url)
        var threw = false
        do { try rig.vault.renameProject(h, to: "Anything") } catch { threw = true }
        libCheck("about: a rename of a project.json that cannot be read throws and leaves the file as it was", threw && (try? Data(contentsOf: url)) == before && FileManager.default.fileExists(atPath: rig.root.appendingPathComponent(h).path))
        try? rig.vault.reload()
    }

    // ---- model: about(of:), failure is told, Copy does not change ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig)
        let comments = rig.model.items.map { rig.model.comment($0) }
        libCheck("about: the model saves and reads it, and it survives a reload", rig.model.setAbout("Guest checkout", in: h) && { rig.model.reload(); return rig.model.about(of: h) == "Guest checkout" }())
        libCheck("about: Copy comments are identical with and without About, and never contain it", comments == rig.model.items.map { rig.model.comment($0) } && !comments.contains { $0.contains("Guest checkout") })
        try? "{ not json".data(using: .utf8)!.write(to: rig.root.appendingPathComponent(h).appendingPathComponent("project.json"))
        let ok = rig.model.setAbout("This cannot be saved", in: h)
        libCheck("about: a failed write returns false and the island says the save failed", !ok && rig.model.view == .error(.saveFailed))
    }

    // ---- Hand off ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig)
        let b = HandoffBuilder(vaultRoot: rig.root, now: LibRig.now, calendar: utc)
        let plain = try? b.build(projectID: h, projectName: "Harbor", items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        let plainMD = plain.flatMap { try? String(contentsOf: $0.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8) } ?? ""
        let withEmpty = try? b.build(projectID: h, projectName: "Harbor", about: "  \n ", items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        let emptyMD = withEmpty.flatMap { try? String(contentsOf: $0.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8) } ?? "x"
        libCheck("about: an empty About leaves HANDOFF.md byte for byte as it was", !plainMD.isEmpty && plainMD == emptyMD)
        let about = "Guest checkout.\nFor first-time buyers.\nGoal: fewer drop-offs."
        let r = try? b.build(projectID: h, projectName: "Harbor", about: about, items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        let md = r.flatMap { try? String(contentsOf: $0.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8) } ?? ""
        // Everything after the heading must be exactly what the file held before About existed, so About adds its own lines and nothing else.
        let head = "# Harbor\n\n"
        let expected = head + about + "\n\n" + String(plainMD.dropFirst(head.count))
        libCheck("about: HANDOFF.md is the heading, then About with its line breaks, then the file as it was", plainMD.hasPrefix(head) && md == expected, md.split(separator: "\n", omittingEmptySubsequences: false).prefix(7).joined(separator: " | "))
        libCheck("about: the text appears once and before the first item comment", md.components(separatedBy: "Guest checkout.").count == 2 && (md.range(of: "Goal: fewer drop-offs.")!.lowerBound < md.range(of: "#10")!.lowerBound))
        let week = try? b.build(projectID: h, projectName: "Harbor", about: about, items: rig.model.items, scope: .thisWeek, comment: { rig.model.comment($0) })
        libCheck("about: the This week folder carries it too", week.flatMap { try? String(contentsOf: $0.folder.appendingPathComponent("HANDOFF.md"), encoding: .utf8) }?.contains("For first-time buyers.") ?? false)
        let long = String(repeating: "Long about text. ", count: 300)
        let big = try? b.build(projectID: h, projectName: "Harbor", about: long, items: rig.model.items, scope: .everything, comment: { rig.model.comment($0) })
        libCheck("about: a 5,000 character About leaves the prompt under 560 characters and out of it", (big?.prompt.count ?? 9999) < HandoffBuilder.promptMax && !(big?.prompt.contains("Long about text") ?? true))

        // The controller reads it from the model, so what is on screen reaches the folder.
        rig.model.setAbout("Seen by the agent", in: h)
        let hc = HandoffController(model: rig.model, projectID: h)
        hc.showInFinder()
        let written = (try? String(contentsOf: b.folderURL(project: h, scope: .everything).appendingPathComponent("HANDOFF.md"), encoding: .utf8)) ?? ""
        libCheck("about: the Hand off sheet writes the project's About into HANDOFF.md", written.contains("Seen by the agent"))
    }

    // ---- the Library's draft ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let sched = rig.model.scheduler as! LibSched
        let a = harborID(rig)
        let b = rig.model.projects.first { $0.id != a && $0.name != "Harbor" }!.id
        rig.model.libraryProject = a
        let st = LibraryState(model: rig.model)
        // PRD 5.18: About is edited on the project settings page. It replaces the header above the timeline.
        libCheck("about state: the field shows on a project's settings page, not above the timeline, not on All projects, not on Settings",
                 !st.showsAbout && { st.showProjectSettings(); let on = st.showsAbout; st.leaveProjectSettings(); let off = !st.showsAbout
                     rig.model.libraryProject = nil; st.projectChanged(); let r1 = !st.showsAbout; rig.model.libraryProject = a; st.projectChanged(); st.showSettings(); let r3 = !st.showsAbout; st.leaveSettings(); return on && off && r1 && r3 }())

        // Typing waits. A key press writes nothing. The timer writes.
        st.aboutDraft = "Typed text"; st.aboutEdited()
        libCheck("about state: a key press schedules a save and writes nothing", sched.pending["about"] != nil && rig.model.about(of: a) == "")
        sched.pending["about"]?()
        libCheck("about state: the timer writes it", rig.model.about(of: a) == "Typed text")
        st.aboutDraft = "Typed text   "; st.aboutEdited(); sched.pending["about"]?()
        libCheck("about state: a pause in typing does not trim the field under the cursor", st.aboutDraft == "Typed text   ", "\"\(st.aboutDraft)\"")
        st.commitAbout()
        libCheck("about state: leaving the field shows the trimmed text and clears the timer", st.aboutDraft == "Typed text" && sched.pending["about"] == nil)

        // The one that matters: the project changes first, and the text still goes to the project it was typed for.
        st.aboutDraft = "Typed for Harbor, then I click another project"
        rig.model.libraryProject = b          // the sidebar sets this before it calls projectChanged()
        st.projectChanged()
        libCheck("about state: text typed in one project is saved to that project when the user moves to another", rig.model.about(of: a) == "Typed for Harbor, then I click another project" && rig.model.about(of: b) == "")
        libCheck("about state: the field then shows the other project's text, which is empty", st.aboutDraft == "" && st.aboutProject == b)

        // A failed write keeps the draft.
        rig.model.libraryProject = a; st.projectChanged()
        try? "{ not json".data(using: .utf8)!.write(to: rig.root.appendingPathComponent(a).appendingPathComponent("project.json"))
        st.aboutDraft = "This will not save"
        libCheck("about state: a failed write returns false and keeps what was typed", !st.commitAbout() && st.aboutDraft == "This will not save")
    }

    // ---- Hand off on the project page saves the About field first (the page has no sheet to open in between) ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let a = harborID(rig)
        rig.model.libraryProject = a
        let st = LibraryState(model: rig.model)
        st.projectChanged(); st.showProjectSettings()
        st.aboutDraft = "Typed, not yet saved"
        libCheck("about state: the typed text is not on disk before Hand off runs", rig.model.about(of: a) != "Typed, not yet saved")
        st.handoff?.reveal = { _ in }
        st.handoff?.copyPrompt()
        libCheck("about state: Copy the prompt on the page saves the About field first", rig.model.about(of: a) == "Typed, not yet saved", rig.model.about(of: a))
        let md = (try? String(contentsOf: st.handoff!.folderURLForChecks.appendingPathComponent("HANDOFF.md"), encoding: .utf8)) ?? ""
        libCheck("about state: HANDOFF.md carries the About text that was just typed", md.contains("Typed, not yet saved"))
        libCheck("about state: the typed text is still in the field, cursor kept", st.aboutDraft == "Typed, not yet saved")
    }

    // ---- the window saves on resign key and on close, and reloads on show ----
    do {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
        let rig = LibRig(); defer { rig.cleanup() }
        let a = harborID(rig)
        rig.model.libraryProject = a
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary"); defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
        let c = LibraryWindowController(model: rig.model)
        c.show(); libSpin(4)
        c.state.aboutDraft = "Saved when the window loses the keyboard"
        c.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        libCheck("about window: losing the keyboard saves the field", rig.model.about(of: a) == "Saved when the window loses the keyboard")
        c.state.aboutDraft = "Saved when the window closes"
        c.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        libCheck("about window: closing saves the field", rig.model.about(of: a) == "Saved when the window closes")
        try? rig.vault.setAbout(a, "Changed on disk behind the window")
        rig.model.reload(); c.show(); libSpin(2)
        libCheck("about window: show reloads the text from disk", c.state.aboutDraft == "Changed on disk behind the window", c.state.aboutDraft)
        c.window?.close()
    }

    // ---- the word ----
    libCheck("about words: the placeholder is checked for banned words, and the page that shows it is a counted state", Words.everyString.contains(Words.Library.about) && Words.libraryBudgets.contains { $0.state.contains("project settings") && $0.strings.contains(Words.Library.aboutLabel) })
}
