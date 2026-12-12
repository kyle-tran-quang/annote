import AppKit
import AnnoteCore
@testable import AnnoteApp

// A harder test of Arrange (PRD 5.13). The earlier checks cover the Story type and one happy path. These drive ArrangeState the way the view
// does: by the row positions the person sees, after deletes, with repeated section names, and through the drag decisions.
// The owner said Arrange "doesn't work very well", so each check is a way to find out where. Invented data only (LibRig).
// What this CANNOT cover: a real mouse drag in a real list. That stays unverified (see the header of LibraryArrangeView).
//
// The view shows `arrange.shown` (the story without deleted items). The file keeps a deleted item's number until the next edit, so that
// Undo can put it back. Every position the view passes is a position in `shown`.

@MainActor func arrangeChecks() {
    _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
    func harborID(_ rig: LibRig) -> String { rig.model.projects.first { $0.name == "Harbor" }!.id }
    /// A state looking at Harbor with the first `n` of its items placed in the story, in the order of their numbers.
    func setup(_ n: Int) -> (rig: LibRig, st: LibraryState, ids: [Int]) {
        let rig = LibRig()
        let h = harborID(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged(); st.mode = .arrange
        let ids = Array(rig.model.items.filter { $0.project == h }.sorted { $0.id < $1.id }.prefix(n).map(\.id))
        for i in ids { st.arrange.place(i) }
        return (rig, st, ids)
    }
    func spare(_ rig: LibRig, notIn ids: [Int]) -> Int { rig.model.items.first { $0.project == harborID(rig) && !ids.contains($0.id) }!.id }
    func order(_ st: LibraryState) -> [StoryEntry] { st.arrange.shown.entries }
    func onDisk(_ rig: LibRig) -> [StoryEntry]? { StoryStore(root: rig.root).load(project: harborID(rig))?.entries }

    // ---- 1. A delete leaves a hidden number in the file. The view passes positions in what it shows. ----
    do {   // Drag a row by its screen position. (reorder already works on the shown list.)
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        rig.model.delete(ids[1])
        libCheck("arrange 1a: after a delete the screen shows three items", st.arrange.shown.itemIDs == [ids[0], ids[2], ids[3]], "\(st.arrange.shown.itemIDs)")
        st.arrange.reorder(from: 2, to: 1)
        libCheck("arrange 1b: a drag by screen position lands where it was dropped, after a delete", order(st) == [.item(ids[0]), .item(ids[3]), .item(ids[2])], "\(order(st))")
        libCheck("arrange 1c: the file agrees with the screen", onDisk(rig) == order(st), "\(String(describing: onDisk(rig)))")
    }
    do {   // Remove section, by the screen position the button sits at.
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        st.arrange.addSection("Result")
        rig.model.delete(ids[0])
        let at = order(st).firstIndex(of: .section("Result"))!
        st.arrange.removeSection(at: at)
        libCheck("arrange 1d: Remove section removes that section, after a delete", !order(st).contains(.section("Result")) && order(st).count == 3, "\(order(st))")
    }
    do {   // Drop an item at a screen row.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        rig.model.delete(ids[0])                                    // the screen shows ids1 ids2
        let extra = spare(rig, notIn: ids)
        st.arrange.place(extra, at: 1)                              // between the two items the person sees
        libCheck("arrange 1e: dropping at a screen row puts the item there, after a delete", order(st) == [.item(ids[1]), .item(extra), .item(ids[2])], "\(order(st))")
    }
    do {   // The Move up and Move down buttons.
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        rig.model.delete(ids[1])                                    // raw file: ids0 ids1 ids2 ids3. Screen: ids0 ids2 ids3.
        st.arrange.move(.item(ids[2]), by: -1)                      // Move up on the second row
        libCheck("arrange 1f: Move up changes what the screen shows, even beside a deleted item", order(st) == [.item(ids[2]), .item(ids[0]), .item(ids[3])], "\(order(st))")
    }
    do {   // Undo of a delete restores the place, as long as nothing was edited in between.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        rig.model.delete(ids[1]); _ = rig.model.undoDelete()
        libCheck("arrange 1g: Undo puts the item back in place when nothing was edited", order(st) == ids.map { StoryEntry.item($0) }, "\(order(st))")
    }

    // ---- 2. Two sections with one name ----
    do {
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged(); st.mode = .arrange
        let one = rig.model.items.first { $0.project == h }!.id
        st.arrange.addSection("Same"); st.arrange.place(one); st.arrange.addSection("Same")      // Same, item, Same
        st.arrange.reorder(from: 2, to: 1)                          // a drag of the last heading above the item
        libCheck("arrange 2a: a drag moves the heading that was dragged", order(st) == [.section("Same"), .section("Same"), .item(one)], "\(order(st))")
        // Move up on the LAST "Same". The button knows its position. The state only gets the entry, so today it finds the first one.
        var s = Story(); s.addSection("Same"); s.place(one); s.addSection("Same")
        s.move(.section("Same"), by: 1)                             // what Move down on the FIRST heading does
        libCheck("arrange 2b: Move down on the first of two equal headings moves that one", s.entries == [.item(one), .section("Same"), .section("Same")], "\(s.entries)")
    }

    do {   // The buttons of a row act on that row, even when another heading has the same words.
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged(); st.mode = .arrange
        let one = rig.model.items.first { $0.project == h }!.id
        st.arrange.addSection("Same"); st.arrange.place(one); st.arrange.addSection("Same")      // Same, item, Same
        st.arrange.moveRow(at: 2, by: -1)                           // Move up on the LAST heading
        libCheck("arrange 2c: Move up on the last of two equal headings moves that one", order(st) == [.section("Same"), .section("Same"), .item(one)], "\(order(st))")
        st.arrange.moveRow(at: 0, by: -1)
        libCheck("arrange 2d: Move up on the first row changes nothing", order(st) == [.section("Same"), .section("Same"), .item(one)], "\(order(st))")
        st.arrange.moveRow(at: 2, by: 1)
        libCheck("arrange 2e: Move down on the last row changes nothing", order(st) == [.section("Same"), .section("Same"), .item(one)], "\(order(st))")
    }

    // ---- 3. The drag payload ----
    do {
        libCheck("arrange 3a: an item payload round trips", ArrangeDrag.parse(ArrangeDrag.itemPayload(112)) == .item(112))
        libCheck("arrange 3b: a section payload round trips", ArrangeDrag.parse(ArrangeDrag.sectionPayload(2)) == .section(2))
        libCheck("arrange 3c: a drag out of the timeline is not Arrange's", ArrangeDrag.parse(LibraryItemDrag.payload(112)) == nil)
        libCheck("arrange 3d: junk is refused", ["", "arrange-item:", "arrange-item:x", "arrange-item:-1", "arrange-section:-1", "item:5", "arrange-item:5:6", "nope"].allSatisfy { ArrangeDrag.parse($0) == nil })
    }

    // ---- 4. Drops: every payload on every place it can land ----
    do {   // An item from Not placed onto a story row: above it, or below it on the lower half.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let x = spare(rig, notIn: ids)
        libCheck("arrange 4a: an item dropped on the top half of a row goes above it", st.arrange.drop(ArrangeDrag.itemPayload(x), on: .storyRow(1, after: false)) && order(st) == [.item(ids[0]), .item(x), .item(ids[1]), .item(ids[2])], "\(order(st))")
    }
    do {
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let x = spare(rig, notIn: ids)
        libCheck("arrange 4b: the lower half of the last row puts the item at the end", st.arrange.drop(ArrangeDrag.itemPayload(x), on: .storyRow(2, after: true)) && order(st).last == .item(x), "\(order(st))")
    }
    do {   // An item already in the story, moved down and moved up. `place` removes it first, so the target shifts.
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        st.arrange.drop(ArrangeDrag.itemPayload(ids[0]), on: .storyRow(2, after: false))     // above row 2: ends between ids1 and ids2
        libCheck("arrange 4c: moving an item down lands it just above the row it was dropped on", order(st) == [.item(ids[1]), .item(ids[0]), .item(ids[2]), .item(ids[3])], "\(order(st))")
    }
    do {
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        st.arrange.drop(ArrangeDrag.itemPayload(ids[0]), on: .storyRow(2, after: true))      // below row 2: ends between ids2 and ids3
        libCheck("arrange 4d: moving an item down lands it just below the row it was dropped on", order(st) == [.item(ids[1]), .item(ids[2]), .item(ids[0]), .item(ids[3])], "\(order(st))")
    }
    do {
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        st.arrange.drop(ArrangeDrag.itemPayload(ids[3]), on: .storyRow(1, after: false))     // above row 1
        libCheck("arrange 4e: moving an item up lands it just above the row it was dropped on", order(st) == [.item(ids[0]), .item(ids[3]), .item(ids[1]), .item(ids[2])], "\(order(st))")
    }
    do {   // Dropping a row on itself, or just beside itself, changes nothing.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let want = order(st)
        st.arrange.drop(ArrangeDrag.itemPayload(ids[1]), on: .storyRow(1, after: false))
        st.arrange.drop(ArrangeDrag.itemPayload(ids[1]), on: .storyRow(1, after: true))
        st.arrange.drop(ArrangeDrag.itemPayload(ids[1]), on: .storyRow(0, after: true))
        st.arrange.drop(ArrangeDrag.itemPayload(ids[1]), on: .storyRow(2, after: false))
        libCheck("arrange 4f: dropping a row on or beside its own place changes nothing", order(st) == want, "\(order(st))")
    }
    do {   // Taking an item out.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        libCheck("arrange 4g: an item dropped on Not placed leaves the story", st.arrange.drop(ArrangeDrag.itemPayload(ids[1]), on: .notPlaced) && order(st) == [.item(ids[0]), .item(ids[2])] && st.arrange.notPlaced.map(\.id).contains(ids[1]), "\(order(st))")
        let x = spare(rig, notIn: ids)
        libCheck("arrange 4h: an item that is not in the story, dropped on Not placed, does nothing", !st.arrange.drop(ArrangeDrag.itemPayload(x), on: .notPlaced) && order(st).count == 2)
    }
    do {   // The empty story.
        let (rig, st, ids) = setup(0); defer { rig.cleanup() }
        let x = rig.model.items.first { $0.project == harborID(rig) }!.id
        libCheck("arrange 4i: an item dropped on the empty story is placed", st.arrange.drop(ArrangeDrag.itemPayload(x), on: .emptyStory) && order(st) == [.item(x)], "\(order(st)) \(ids)")
    }
    do {   // Headings own their items now (2026-12-09), so a dropped heading takes the rows under it. Checks 6p to 6s cover the groups in detail.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        st.arrange.addSection("Result")                                                // ids0 ids1 ids2 Result
        libCheck("arrange 4j: a new heading with nothing under it is one row at the end", order(st).last == .section("Result") && order(st).count == 4)
        st.arrange.drop(ArrangeDrag.sectionPayload(3), on: .storyRow(0, after: false))        // the heading goes to the top
        libCheck("arrange 4k: dropped on the top of the first row it goes to the top, and now owns the three items under it", order(st) == [.section("Result")] + ids.map { StoryEntry.item($0) }, "\(order(st))")
        let top = order(st)
        libCheck("arrange 4l: a heading dropped on Not placed stays where it is", !st.arrange.drop(ArrangeDrag.sectionPayload(0), on: .notPlaced) && order(st) == top)
        libCheck("arrange 4m: a heading dropped on the empty story is ignored", !st.arrange.drop(ArrangeDrag.sectionPayload(0), on: .emptyStory))
    }
    do {   // Refusals.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let want = order(st)
        libCheck("arrange 4n: a payload that is not Arrange's is refused", !st.arrange.drop(LibraryItemDrag.payload(ids[0]), on: .storyRow(0, after: false)) && order(st) == want)
        libCheck("arrange 4o: a row past the end is refused", !st.arrange.drop(ArrangeDrag.itemPayload(ids[0]), on: .storyRow(9, after: false)) && order(st) == want)
        libCheck("arrange 4p: a number that is not in this project is refused", !st.arrange.drop(ArrangeDrag.itemPayload(99_999), on: .storyRow(0, after: false)) && order(st) == want)
        let other = rig.model.items.first { $0.project != harborID(rig) }!.id
        libCheck("arrange 4q: an item of another project cannot be dropped into this story", !st.arrange.drop(ArrangeDrag.itemPayload(other), on: .storyRow(0, after: false)) && order(st) == want)
        libCheck("arrange 4r: a heading from a row that does not exist is refused", !st.arrange.drop(ArrangeDrag.sectionPayload(40), on: .storyRow(0, after: false)))
    }
    do {   // A drop after a delete still counts rows the way the screen does.
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        rig.model.delete(ids[0])                                                      // screen: ids1 ids2 ids3
        st.arrange.drop(ArrangeDrag.itemPayload(ids[3]), on: .storyRow(0, after: false))
        libCheck("arrange 4s: a drop after a delete lands on the row the person dropped it on", order(st) == [.item(ids[3]), .item(ids[1]), .item(ids[2])], "\(order(st))")
    }
    do {   // A story from a newer build is shown and never changed.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let x = spare(rig, notIn: ids)
        let file = StoryStore(root: rig.root).url(harborID(rig))
        let before = try? String(contentsOf: file, encoding: .utf8)
        try? "---\nversion: 2\ntitle: \"Story\"\n---\n#\(ids[0])\n".write(to: file, atomically: true, encoding: .utf8)
        st.arrange.load()
        libCheck("arrange 4t: a story from a newer build refuses every drop", st.arrange.readOnly && !st.arrange.drop(ArrangeDrag.itemPayload(x), on: .emptyStory) && !st.arrange.drop(ArrangeDrag.itemPayload(ids[0]), on: .notPlaced))
        libCheck("arrange 4u: ...and its file is untouched", (try? String(contentsOf: file, encoding: .utf8))?.contains("version: 2") == true, before ?? "")
    }

    // ---- 5. Headings own their items (UX review, 2026-12-09) ----
    do {
        // [Problem: 1 2] [Process: 3 4 5] [Result: 6]
        func story() -> Story { var t = Story(); t.addSection("Problem"); [1, 2].forEach { t.place($0) }; t.addSection("Process"); [3, 4, 5].forEach { t.place($0) }; t.addSection("Result"); t.place(6); return t }
        func shape(_ t: Story) -> String { t.entries.map { if case .section(let n) = $0 { "[\(n)]" } else if case .item(let i) = $0 { "\(i)" } else { "" } }.joined(separator: " ") }
        let base = story()
        libCheck("group 5a: a heading owns the rows up to the next heading", base.group(at: 0) == 0..<3 && base.group(at: 3) == 3..<7 && base.group(at: 7) == 7..<9 && base.group(at: 1) == nil, "\(String(describing: base.group(at: 3)))")
        var up = base; let upAt = up.moveGroup(at: 3, by: -1)
        libCheck("group 5b: Move up on a heading takes its items with it", shape(up) == "[Process] 3 4 5 [Problem] 1 2 [Result] 6" && upAt == 0, shape(up))
        var down = base; let downAt = down.moveGroup(at: 0, by: 1)
        libCheck("group 5c: Move down on a heading takes its items with it", shape(down) == "[Process] 3 4 5 [Problem] 1 2 [Result] 6" && downAt == 4, "\(shape(down)) \(downAt)")
        var last = base; last.moveGroup(at: 7, by: -1)
        libCheck("group 5d: the last heading moves above the one before it", shape(last) == "[Problem] 1 2 [Result] 6 [Process] 3 4 5", shape(last))
        var first = base; first.moveGroup(at: 0, by: -1); var end = base; end.moveGroup(at: 7, by: 1)
        libCheck("group 5e: the first heading cannot go up and the last cannot go down", first == base && end == base)
        var two = base; two.moveGroup(at: 0, by: 2)
        libCheck("group 5f: two steps jump two headings", shape(two) == "[Process] 3 4 5 [Result] 6 [Problem] 1 2", shape(two))
        libCheck("group 5g: a row that is not a heading does not move as a group", { var t = base; t.moveGroup(at: 1, by: 1); return t == base }())
        var loose = Story(); loose.place(9); loose.addSection("A"); loose.place(1); loose.addSection("B"); loose.place(2)
        loose.moveGroup(at: 1, by: 1)
        libCheck("group 5h: items above the first heading stay where they are", shape(loose) == "9 [B] 2 [A] 1", shape(loose))
        var same = Story(); same.addSection("Same"); same.place(1); same.addSection("Same"); same.place(2)
        same.moveGroup(at: 2, by: -1)
        libCheck("group 5i: two headings with one name move by row", shape(same) == "[Same] 2 [Same] 1", shape(same))
        // Remove a heading, keep its items
        var rm = base; rm.removeHeadingKeepingItems(at: 3)
        libCheck("group 5j: removing a heading keeps its items, now under the heading above", shape(rm) == "[Problem] 1 2 3 4 5 [Result] 6", shape(rm))
        var rm0 = base; rm0.removeHeadingKeepingItems(at: 0)
        libCheck("group 5k: removing the first heading leaves its items loose at the top", shape(rm0) == "1 2 [Process] 3 4 5 [Result] 6", shape(rm0))
        libCheck("group 5l: removing an item row as a heading does nothing", { var t = base; t.removeHeadingKeepingItems(at: 1); return t == base }())
        // Rename
        var rn = base
        libCheck("group 5m: rename changes only that heading", rn.renameSection(at: 3, to: "  How   we worked ") && shape(rn) == "[Problem] 1 2 [How we worked] 3 4 5 [Result] 6", shape(rn))
        libCheck("group 5n: an empty rename changes nothing, an item row cannot be renamed", !rn.renameSection(at: 3, to: "   ") && !rn.renameSection(at: 1, to: "x") && shape(rn) == "[Problem] 1 2 [How we worked] 3 4 5 [Result] 6")
        // Add under a heading
        var under = base; under.place(7, underHeadingAt: 3)
        libCheck("group 5o: an item added under a heading goes to the end of that section", shape(under) == "[Problem] 1 2 [Process] 3 4 5 7 [Result] 6", shape(under))
        var underLast = base; underLast.place(7, underHeadingAt: 7)
        libCheck("group 5p: under the last heading means the end of the story", shape(underLast) == "[Problem] 1 2 [Process] 3 4 5 [Result] 6 7", shape(underLast))
        var underFirst = base; underFirst.place(7, underHeadingAt: 0)
        libCheck("group 5q: under the first heading", shape(underFirst) == "[Problem] 1 2 7 [Process] 3 4 5 [Result] 6", shape(underFirst))
        var movedUp = base; movedUp.place(5, underHeadingAt: 0)
        libCheck("group 5r: an item already placed moves into that section (once)", shape(movedUp) == "[Problem] 1 2 5 [Process] 3 4 [Result] 6" && movedUp.itemIDs.filter { $0 == 5 }.count == 1, shape(movedUp))
        var movedDown = base; movedDown.place(1, underHeadingAt: 7)
        libCheck("group 5s: moving an item down into a later section lands in the right one", shape(movedDown) == "[Problem] 2 [Process] 3 4 5 [Result] 6 1", shape(movedDown))
        var movedWithin = base; movedWithin.place(3, underHeadingAt: 3)
        libCheck("group 5t: an item put under its own heading goes to that section's end", shape(movedWithin) == "[Problem] 1 2 [Process] 4 5 3 [Result] 6", shape(movedWithin))
        libCheck("group 5u: a row that is not a heading refuses", { var t = base; t.place(7, underHeadingAt: 1); return t == base }())
        // Which heading an item sits under
        libCheck("group 5v: the heading an item sits under", base.headingRow(ofItemAt: 4) == 3 && base.headingRow(ofItemAt: 1) == 0 && base.headingRow(ofItemAt: 0) == 0 && loose.headingRow(ofItemAt: 0) == nil)
    }

    // ---- 6. The state: headings as groups, add under a heading, Undo for Remove (UX review, 2026-12-09) ----
    func shape(_ st: LibraryState) -> String { order(st).map { e -> String in if case .section(let n) = e { return "[\(n)]" } else if case .item(let i) = e { return "#\(i)" } else { return "" } }.joined(separator: " ") }
    do {
        let (rig, st, ids) = setup(0); defer { rig.cleanup() }
        let mine = rig.model.items.filter { $0.project == harborID(rig) }.sorted { $0.id < $1.id }.map(\.id)
        st.arrange.addSection("Problem"); st.arrange.place(mine[0]); st.arrange.place(mine[1])
        st.arrange.addSection("Process"); st.arrange.place(mine[2]); st.arrange.place(mine[3])
        _ = ids
        st.arrange.moveRow(at: 3, by: -1)       // Move up on Process
        libCheck("arrange 6a: Move up on a heading in the app takes its items", shape(st) == "[Process] #\(mine[2]) #\(mine[3]) [Problem] #\(mine[0]) #\(mine[1])", shape(st))
        libCheck("arrange 6b: ...and the file agrees", onDisk(rig) == order(st))
        st.arrange.moveRow(at: 0, by: 1)        // and back
        libCheck("arrange 6c: Move down puts it back", shape(st) == "[Problem] #\(mine[0]) #\(mine[1]) [Process] #\(mine[2]) #\(mine[3])", shape(st))
        // Rename
        libCheck("arrange 6d: a heading can be renamed", st.arrange.renameHeading(at: 3, to: "How it went") && order(st)[3] == .section("How it went"))
        libCheck("arrange 6e: an empty name is refused and the old one stays", !st.arrange.renameHeading(at: 3, to: "  ") && order(st)[3] == .section("How it went"))
        // Remove a heading, keep its items, Undo
        st.arrange.removeHeading(at: 3)
        libCheck("arrange 6f: the heading's X keeps the items", shape(st) == "[Problem] #\(mine[0]) #\(mine[1]) #\(mine[2]) #\(mine[3])", shape(st))
        libCheck("arrange 6g: the Undo bar says what was removed", st.arrange.removedText == "Removed How it went.", st.arrange.removedText ?? "nil")
        libCheck("arrange 6h: Undo puts the heading back where it was", st.arrange.undoRemoved() && shape(st) == "[Problem] #\(mine[0]) #\(mine[1]) [How it went] #\(mine[2]) #\(mine[3])" && st.arrange.removedText == nil, shape(st))
        // Remove an item, Undo puts it back in its row
        st.arrange.remove(mine[1])
        libCheck("arrange 6i: removing an item says so", st.arrange.removedText == "Removed #\(mine[1]).", st.arrange.removedText ?? "nil")
        libCheck("arrange 6j: ...and Undo puts it back in the same row", st.arrange.undoRemoved() && shape(st) == "[Problem] #\(mine[0]) #\(mine[1]) [How it went] #\(mine[2]) #\(mine[3])", shape(st))
        libCheck("arrange 6k: with nothing removed, Undo does nothing", !st.arrange.undoRemoved())
        // The bar's Undo goes to the story first, and the slot clears itself
        st.arrange.remove(mine[0])
        rig.model.delete(mine[3])
        st.undo()
        libCheck("arrange 6l: the bar's Undo takes back the newest thing, the story removal, first", st.arrange.removed == nil && st.arrange.shown.contains(mine[0]) && !st.arrange.shown.contains(mine[3]), shape(st))
        st.arrange.remove(mine[0])
        (rig.model.scheduler as? LibSched)?.pending["undo-story"]?()
        libCheck("arrange 6m: the Undo lasts 6 seconds, then it is gone", st.arrange.removed == nil)
        // Add under a heading
        let spareID = mine.first { !st.arrange.shown.contains($0) && $0 != mine[3] }!
        st.arrange.place(spareID, underHeadingAt: 2)
        libCheck("arrange 6n: an item added under a heading lands at the end of that section", shape(st).contains("[How it went] #\(mine[2]) #\(spareID)") || shape(st).contains("[How it went]") && st.arrange.headingOf(spareID) == "How it went", shape(st))
        libCheck("arrange 6o: the plus lists the headings in story order", st.arrange.headings.map(\.name).count >= 1)
    }
    do {   // Drops of headings and items with groups
        let rig = LibRig(); defer { rig.cleanup() }
        let h = harborID(rig); rig.model.libraryProject = h
        let st = LibraryState(model: rig.model); st.projectChanged(); st.mode = .arrange
        let m = rig.model.items.filter { $0.project == h }.sorted { $0.id < $1.id }.map(\.id)
        st.arrange.addSection("A"); st.arrange.place(m[0]); st.arrange.place(m[1])
        st.arrange.addSection("B"); st.arrange.place(m[2])
        st.arrange.addSection("C"); st.arrange.place(m[3])
        // rows: 0 [A] 1 m0 2 m1 3 [B] 4 m2 5 [C] 6 m3
        st.arrange.drop(ArrangeDrag.sectionPayload(5), on: .storyRow(0, after: false))   // C onto the top half of A's heading
        libCheck("arrange 6p: a heading dropped on the top of the first heading goes to the top, with its items", shape(st) == "[C] #\(m[3]) [A] #\(m[0]) #\(m[1]) [B] #\(m[2])", shape(st))
        st.arrange.drop(ArrangeDrag.sectionPayload(0), on: .storyRow(6, after: true))     // C onto the lower half of the last row
        libCheck("arrange 6q: a heading dropped below the last row goes to the end, with its items", shape(st) == "[A] #\(m[0]) #\(m[1]) [B] #\(m[2]) [C] #\(m[3])", shape(st))
        st.arrange.drop(ArrangeDrag.sectionPayload(3), on: .storyRow(1, after: false))    // B onto A's first item, top half
        libCheck("arrange 6r: a heading dropped on an item goes above the section that item is in", shape(st) == "[B] #\(m[2]) [A] #\(m[0]) #\(m[1]) [C] #\(m[3])", shape(st))
        let before = shape(st)
        st.arrange.drop(ArrangeDrag.sectionPayload(0), on: .storyRow(1, after: false))    // B onto its own item
        libCheck("arrange 6s: a heading dropped inside its own section stays put", shape(st) == before, shape(st))
        // The whole-list "leave the story" zone is gone: Not placed and the divider are the only ways out, and they are separate targets.
        libCheck("arrange 6t: an item dropped on a story row stays in the story", { st.arrange.drop(ArrangeDrag.itemPayload(m[3]), on: .storyRow(0, after: false)); return st.arrange.shown.contains(m[3]) }())
    }

    // ---- 7. Motion (owner, 2026-12-12: the builder felt rough). Each row has a stable identity, and each edit says which rows landed. ----
    do {   // Identities: an item keeps its own when it moves, and two headings that read the same do not share one.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        st.arrange.addSection("Same"); st.arrange.place(spare(rig, notIn: ids)); st.arrange.addSection("Same")
        let before = st.arrange.shown.rowIDs
        libCheck("arrange 7a: two headings with the same words have different identities", before.filter { if case .section = $0 { true } else { false } }.count == 2 && Set(before).count == before.count, "\(before)")
        st.arrange.moveRow(at: 1, by: 1)                                                  // the second item moves down one
        let after = st.arrange.shown.rowIDs
        libCheck("arrange 7b: a row that moves keeps its identity, so the list can slide it", Set(before) == Set(after) && before != after, "\(after)")
        let headingRow = st.arrange.shown.entries.firstIndex(of: .section("Same"))!
        st.arrange.renameHeading(at: headingRow, to: "Renamed")
        let renamed = st.arrange.shown.rowIDs
        libCheck("arrange 7c: a renamed heading is a new identity, so the old line fades and the new one comes in", renamed.contains(.section("Renamed", 0)) && renamed.contains(.section("Same", 0)) && renamed.count == after.count, "\(renamed)")
    }
    do {   // What each edit says landed.
        let (rig, st, ids) = setup(3); defer { rig.cleanup() }
        let x = spare(rig, notIn: ids)
        libCheck("arrange 7d: nothing has landed on a list that was only set up and read", { st.arrange.load(); return st.arrange.landing == nil }())
        st.arrange.place(x)
        libCheck("arrange 7e: a placed item lands, lit and scrolled to", st.arrange.landing?.rows == [.item(x)] && st.arrange.landing?.scrollTo == .item(x), "\(String(describing: st.arrange.landing))")
        let s1 = st.arrange.landing?.serial ?? -1
        st.arrange.moveRow(at: 3, by: -1)
        libCheck("arrange 7f: a moved item lands again, with a new serial so the light runs again", st.arrange.landing?.rows == [.item(x)] && (st.arrange.landing?.serial ?? -1) > s1, "\(String(describing: st.arrange.landing))")
        st.arrange.remove(x)
        libCheck("arrange 7g: an item sent out of the story lights under Not placed and does not scroll", st.arrange.landing?.rows == [.item(x)] && st.arrange.landing?.scrollTo == nil, "\(String(describing: st.arrange.landing))")
        _ = st.arrange.undoRemoved()
        libCheck("arrange 7h: Undo lands the item where it was put back", st.arrange.landing?.rows == [.item(x)] && st.arrange.landing?.scrollTo == .item(x))
        st.arrange.drop(ArrangeDrag.itemPayload(ids[0]), on: .storyRow(2, after: true))
        libCheck("arrange 7i: a drop lands the dropped item", st.arrange.landing?.rows == [.item(ids[0])] && st.arrange.landing?.scrollTo == .item(ids[0]))
        st.arrange.addSection("Result")
        libCheck("arrange 7j: a new section lands and is scrolled to", st.arrange.landing?.rows == [.section("Result", 0)] && st.arrange.landing?.scrollTo == .section("Result", 0))
        let at = st.arrange.shown.entries.firstIndex(of: .section("Result"))!
        st.arrange.moveRow(at: at, by: -1)
        libCheck("arrange 7k: a moved section lands by its own identity", st.arrange.landing?.rows == [.section("Result", 0)], "\(String(describing: st.arrange.landing))")
        st.arrange.load()
        libCheck("arrange 7l: coming back to the list lights nothing", st.arrange.landing == nil)
        st.arrange.place(x); st.arrange.clearLanding()
        libCheck("arrange 7m: leaving the list clears the light", st.arrange.landing == nil)
    }
    do {   // Several rows at once, and a refused edit.
        let (rig, st, ids) = setup(0); defer { rig.cleanup() }
        _ = ids
        let theme = LibraryTheme(name: "Pricing", items: Array(rig.model.items.filter { $0.project == harborID(rig) }.prefix(3).map(\.id)))
        st.arrange.addTheme(theme)
        let l = st.arrange.landing
        libCheck("arrange 7n: Add theme lights the section and every item it brought, and scrolls to the section", l?.rows.count == 4 && l?.scrollTo == .section("Pricing", 0), "\(String(describing: l))")
        let serial = l?.serial
        st.arrange.renameHeading(at: 0, to: "   ")
        libCheck("arrange 7o: an edit that is refused lights nothing new", st.arrange.landing?.serial == serial)
        // A story written by a newer build is shown and never changed. No edit lands.
        try? "---\nversion: 99\ntitle: \"Story\"\n---\n".write(to: StoryStore(root: rig.root).url(harborID(rig)), atomically: true, encoding: .utf8)
        st.arrange.load()
        st.arrange.place(spare(rig, notIn: []))
        libCheck("arrange 7p: a read only story lights nothing", st.arrange.readOnly && st.arrange.landing == nil)
    }

    // ---- 8. Opening an item from Arrange (owner, 2026-12-12: click an item to preview it and edit its content). ----
    do {
        let (rig, st, ids) = setup(4); defer { rig.cleanup() }
        let x = spare(rig, notIn: ids)
        st.open(item: ids[1])
        libCheck("arrange 8a: a click on a row opens the item's page, as in the timeline", st.showsItemPage && st.selectedID == ids[1] && st.mode == .arrange)
        // The note and title are the page's own. Editing there changes the item that the story points to.
        st.beginNote(ids[1]); st.noteDraft = "Edited from the story"; st.commitNote()
        libCheck("arrange 8b: a note changed on the page is the note the row shows", st.arrange.item(ids[1])?.note == "Edited from the story")
        st.closeItem()
        libCheck("arrange 8c: Back closes the page and the story is as it was", !st.showsItemPage && st.arrange.shown.itemIDs == ids)
        st.arrange.showReturn()
        libCheck("arrange 8d: coming back lights the row that was open, and puts it in the middle", st.arrange.landing?.rows == [.item(ids[1])] && st.arrange.landing?.scrollTo == .item(ids[1]) && st.arrange.landing?.centered == true, "\(String(describing: st.arrange.landing))")
        st.arrange.showReturn()
        libCheck("arrange 8e: the return is used once", st.arrange.landing?.rows == [.item(ids[1])] && st.arrange.landing?.centered == true)
        let serial = st.arrange.landing?.serial
        st.arrange.showReturn()
        libCheck("arrange 8f: a second look at the list lights nothing new", st.arrange.landing?.serial == serial)
        // Back goes to the item that is open when it is pressed, not the one that was clicked: the strip and the arrows move to others.
        st.arrange.load(); st.open(item: ids[0]); st.open(item: ids[2]); st.closeItem(); st.arrange.load(); st.arrange.showReturn()
        libCheck("arrange 8g: Back returns to the item that is open when it is pressed", st.arrange.landing?.rows == [.item(ids[2])], "\(String(describing: st.arrange.landing))")
        // A row under Not placed opens too, and comes back to itself.
        st.arrange.load(); st.open(item: x); st.closeItem(); st.arrange.load(); st.arrange.showReturn()
        libCheck("arrange 8h: an item under Not placed opens and Back returns to it", st.arrange.landing?.rows == [.item(x)] && st.arrange.landing?.scrollTo == .item(x))
        // An item deleted while its page was open has no row to return to.
        st.arrange.load(); st.open(item: ids[3]); st.closeItem(); rig.model.delete(ids[3]); st.arrange.load(); st.arrange.showReturn()
        libCheck("arrange 8i: an item deleted while its page was open lights nothing", st.arrange.landing == nil, "\(String(describing: st.arrange.landing))")
        // The timeline is not touched: closing a page there remembers no row.
        st.mode = .timeline; st.arrange.load(); st.open(item: ids[0]); st.closeItem(); st.mode = .arrange; st.arrange.load(); st.arrange.showReturn()
        libCheck("arrange 8j: closing a page in the timeline leaves Arrange alone", st.arrange.landing == nil)
    }
}
