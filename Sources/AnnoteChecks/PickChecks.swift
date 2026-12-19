import AppKit
import Foundation
import AnnoteCore
@testable import AnnoteApp

/// How items are picked in the Library and what the picks lead to (owner, 2026-12-18). `AskSubjectChecks` pins the pure rules of the selection and
/// the chat's subject. These pin the wiring in between: what a click with a modifier does, what a menu acts on, where the picks are let go,
/// and when Cmd-A and Esc apply. No window is made key and nothing is dragged, so the box drag and a real press on a tile are not covered here.
@MainActor func pickChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report("picking items: " + name, ok(), detail()) }

    let rig = LibRig(); defer { rig.cleanup() }
    let harbor = rig.model.projects.first { $0.name == "Harbor" }!.id
    let other = rig.model.projects.first { $0.name != "Harbor" }!.id
    rig.model.libraryProject = harbor
    let server = FakeModelServer(); server.plug(into: rig.model.models)
    let st = LibraryState(model: rig.model); st.projectChanged()
    var keys: NSEvent.ModifierFlags = []
    st.modifiers = { keys }
    let order = LibraryGrouping(now: rig.model.now()).groups(st.shownItems, by: st.stop.by).flatMap { $0.items.map(\.id) }
    check("fixture: a project with at least eight items", order.count >= 8, "\(order.count)")
    guard order.count >= 8 else { return }
    // `order` is built by the same grouping the state reads, so on its own it cannot show that grouping wrong. The Timeline is drawn newest first:
    // the same ids sorted by their own dates are the independent answer.
    let byDate = st.shownItems.sorted { ($0.created, $0.id) > ($1.created, $1.id) }.map(\.id)
    check("fixture: the order the tiles are drawn in is newest first, worked out from the items' own dates", order == byDate, "\(order) \(byDate)")
    let (a, b, c, d, e) = (order[1], order[2], order[3], order[4], order[6])

    // ---------- clicks ----------
    keys = []; st.tileClicked(a)
    check("a plain click opens the item and picks nothing", st.selectedID == a && !st.hasPicks && st.showsItemPage)
    st.closeItem()
    keys = [.command]; st.tileClicked(a)
    check("Cmd-click picks it and does not open it", st.picks.ids == [a] && st.selectedID == nil && !st.showsItemPage)
    st.tileClicked(c)
    check("Cmd-click on another adds it", st.picks.ids == [a, c])
    st.tileClicked(a)
    check("Cmd-click on a picked one takes it away", st.picks.ids == [c], "\(st.picks.ids)")
    keys = [.shift]; st.tileClicked(e)
    check("Shift-click picks the range from the last item clicked, even one just taken away, in the order the tiles are drawn", st.picks.ids == Set(order[order.firstIndex(of: a)!...order.firstIndex(of: e)!]), "\(st.picks.ids.sorted())")
    keys = [.command, .shift]; st.clearPicks(); st.tileClicked(a); st.tileClicked(c)
    check("Shift wins when both are held, as in a list", st.picks.ids == Set(order[order.firstIndex(of: a)!...order.firstIndex(of: c)!]), "\(st.picks.ids.sorted())")
    keys = []; st.clearPicks(); keys = [.command]; st.tileClicked(a); keys = []; st.tileClicked(d)
    check("a plain click on another tile while items are picked opens it and leaves the picks", st.selectedID == d && st.picks.ids == [a], "\(st.picks.ids) \(String(describing: st.selectedID))")
    st.closeItem(); st.clearPicks()

    // ---------- what a menu acts on ----------
    keys = [.command]; st.tileClicked(e); st.tileClicked(a); st.tileClicked(c); keys = []
    check("a menu on a picked tile acts on every pick, in the order drawn", st.targets(for: c) == [a, c, e], "\(st.targets(for: c))")
    check("a menu on a tile that is not picked acts on that tile alone", st.targets(for: d) == [d])
    check("the bar reads the picks in the order drawn", st.picksInOrder == [a, c, e], "\(st.picksInOrder)")
    st.clearPicks()
    keys = [.command]; st.tileClicked(a); keys = []
    check("with one pick, its menu acts on it alone", st.targets(for: a) == [a])
    st.clearPicks()

    // ---------- Ask about ----------
    keys = [.command]; st.tileClicked(a); st.tileClicked(c); keys = []
    st.askAboutPicks()
    check("Ask about opens the Ask pane", st.pane == .ask && st.selectedID == nil)
    check("it sets the chat's subject to exactly the picks, in order", st.ask.subject == [a, c], "\(st.ask.subject)")
    // Two picks can come out of a Set in the right order by luck (a mutation that passed the Set's own order survived on that, 2026-12-18), so the
    // bar is run again on every tile, picked from the last to the first: only the drawn order puts them back, and a Set has 1 chance in 5040 of it.
    st.ask.newChat(); st.clearPicks()
    keys = [.command]; for id in order.prefix(8).reversed() { st.tileClicked(id) }; keys = []
    st.askAboutPicks()
    check("with eight picks made last to first, the bar still asks in the order drawn", st.ask.subject == Array(order.prefix(8)), "\(st.ask.subject) \(Array(order.prefix(8)))")
    st.ask.newChat(); st.clearPicks()
    keys = [.command]; st.tileClicked(a); st.tileClicked(c); keys = []
    st.askAboutPicks()
    check("and the picks are used up", !st.hasPicks)
    st.askAbout([])
    check("Ask about with nothing does nothing", st.ask.subject == [a, c] && st.pane == .ask)
    st.addToChat([e])
    check("Add to chat adds to what the chat is already about", Set(st.ask.subject) == [a, c, e], "\(st.ask.subject)")
    st.addToChat([e])
    check("and adds an item once", st.ask.subject.filter { $0 == e }.count == 1)
    st.ask.newChat()
    check("New chat lets the subject go", st.ask.subject.isEmpty)
    st.pane = .detail
    st.addToChat([d])
    check("Add to chat opens the Ask pane when it is not open", st.pane == .ask && st.ask.subject == [d], "\(st.pane) \(st.ask.subject)")
    st.ask.newChat()
    // The drop on the pane goes through the drag payload, so one item and several both reach the chat.
    let one = ItemsDrag.ids(from: ItemsDrag.payload([a])), many = ItemsDrag.ids(from: ItemsDrag.payload([a, b, c]))
    st.addToChat(one + many)
    check("a drop of one item and a drop of several reach the chat", Set(st.ask.subject) == [a, b, c], "\(st.ask.subject)")
    check("a drop of anything else adds nothing", ItemsDrag.ids(from: "item:5").isEmpty && ItemsDrag.ids(from: "hello").isEmpty)
    st.ask.newChat(); st.pane = .detail

    // ---------- where the picks are let go ----------
    func pick(_ ids: [Int]) { st.clearPicks(); keys = [.command]; ids.forEach { st.tileClicked($0) }; keys = [] }
    pick([a, b])
    st.select(project: other); st.select(project: harbor)
    check("changing project lets them go", !st.hasPicks)
    pick([a, b]); st.mode = .themes
    check("changing the view lets them go", !st.hasPicks); st.mode = .timeline
    pick([a, b]); st.mode = .timeline
    check("setting the same view again keeps them", st.picks.ids == [a, b])
    pick([a, b]); st.showSettings()
    check("opening Settings lets them go", !st.hasPicks)
    st.leaveSettings()
    pick([a, b]); st.showProjectSettings()
    check("opening the project's settings lets them go", !st.hasPicks)
    st.leaveProjectSettings()
    pick([a, b]); st.windowClosed()
    check("closing the window lets them go", !st.hasPicks)
    pick([a, b, c]); st.deleteItem(b)
    check("deleting an item takes it out of the picks and keeps the rest", st.picks.ids == [a, c], "\(st.picks.ids)")
    rig.model.undoLast()
    pick([a, c]); _ = st.moveItem(c, to: other)
    check("moving an item out of the project takes it out of the picks", st.picks.ids == [a], "\(st.picks.ids)")
    st.closeItem()

    // A search hides items, so they are not picked any more. Clearing the search does not bring them back.
    let items = Dictionary(uniqueKeysWithValues: st.shownItems.map { ($0.id, $0) })
    if let target = items[a] {
        pick([a, d])
        st.query = target.title
        let shown = Set(st.shownItems.map(\.id))
        check("fixture: the search keeps one of two picked items and hides the other", shown.contains(a) && !shown.contains(d), "\(shown.count) shown")
        check("a search takes the hidden ones out of the picks", st.picks.ids == Set([a, d]).intersection(shown), "\(st.picks.ids)")
        st.query = ""
        check("and clearing the search does not bring them back", !st.picks.contains(d))
    }
    st.clearPicks()

    // ---------- picks follow what is shown (review, 2026-12-18) ----------
    // A search was the only thing that pruned. Starred only and a zoom change hide items too, and a search cleared on All projects shows the grid.
    // None are starred in the fixture, so one is starred here, through the same call the toolbar's star uses.
    if let first = st.shownItems.first, !first.starred { st.toggleStar(first.id) }
    let starredOne = st.shownItems.first { $0.starred }, plain = st.shownItems.filter { !$0.starred }
    if let starredOne, plain.count >= 2 {
        pick([starredOne.id, plain[0].id, plain[1].id])
        st.starredOnly = true
        check("turning on Starred only takes the hidden picks out and keeps the starred one", st.picks.ids == [starredOne.id], "\(st.picks.ids)")
        st.starredOnly = false
        check("and turning it off does not bring them back", st.picks.ids == [starredOne.id])
        // An item un-starred while the toggle is on stays in view until the zoom changes, and then it goes, and its pick with it.
        st.clearPicks(); st.starredOnly = true
        st.toggleStar(starredOne.id); pick([starredOne.id])
        check("fixture: an item un-starred with the toggle on is kept in view, so it can be picked", st.shownItems.contains { $0.id == starredOne.id } && st.picks.contains(starredOne.id))
        st.setStop(.medium)
        check("a zoom change that drops it takes its pick with it", !st.shownItems.contains { $0.id == starredOne.id } && !st.picks.contains(starredOne.id), "\(st.picks.ids)")
        st.setStop(.closeUp); st.starredOnly = false; st.toggleStar(starredOne.id)
    } else { check("fixture: one starred item and two plain ones in the project", false, "starred \(String(describing: starredOne?.id)) plain \(plain.count)") }
    st.clearPicks()
    st.select(project: nil)
    st.query = "Screenshot"
    check("fixture: a search on All projects shows tiles, not the grid", !st.showsProjectGrid && st.shownItems.count >= 2)
    keys = [.command]; st.tileClicked(st.shownItems[0].id); st.tileClicked(st.shownItems[1].id); keys = []
    check("fixture: two are picked on the search results", st.picks.count == 2)
    st.query = ""
    check("clearing the search shows the project grid, and nothing is picked on it", st.showsProjectGrid && !st.hasPicks, "grid \(st.showsProjectGrid) picks \(st.picks.count)")
    st.select(project: harbor)

    // ---------- Cmd-A and Esc ----------
    UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary")
    let ctl = LibraryWindowController(model: rig.model)
    ctl.show(); ctl.window!.setContentSize(NSSize(width: 1180, height: 760)); libSpin(10)
    defer { ctl.window?.close(); UserDefaults.standard.removeObject(forKey: "NSWindow Frame AnnoteLibrary") }
    let ws = ctl.state
    let cmdA = (code: UInt16(0), flags: NSEvent.ModifierFlags.command, chars: "a"), esc = (code: UInt16(53), flags: NSEvent.ModifierFlags([]))
    ws.select(project: harbor); ws.closeItem(); ws.clearPicks()
    let shownCount = ws.shownItems.count
    check("Cmd-A is left alone while another window is key", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: false) && !ws.hasPicks)
    check("Cmd-A picks every item the Timeline shows", ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && ws.picks.count == shownCount && shownCount > 0, "\(ws.picks.count) of \(shownCount)")
    check("Esc is left alone while another window is key", !ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: false) && ws.hasPicks)
    check("Esc lets the picks go", ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: true) && !ws.hasPicks)
    check("Esc with nothing picked is not taken, so it stays free", !ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: true))
    check("a letter, or Cmd with another letter, is not taken", !ctl.handlePickKey(keyCode: 0, flags: [], characters: "a", isKey: true) && !ctl.handlePickKey(keyCode: 8, flags: [.command], characters: "c", isKey: true) && !ws.hasPicks)
    check("Cmd-Shift-A and Cmd-Option-A are not Select all", !ctl.handlePickKey(keyCode: 0, flags: [.command, .shift], characters: "a", isKey: true) && !ctl.handlePickKey(keyCode: 0, flags: [.command, .option], characters: "a", isKey: true) && !ws.hasPicks)
    // The key is read by what it types. On an AZERTY keyboard the ANSI "A" position (code 0) types "q" and the key labelled A is code 12. Taking
    // position 0 swallowed Cmd-Q before the Quit item saw it (review, 2026-12-18).
    check("on AZERTY the key in the A place types q: Cmd with it is not Select all, so Quit still reaches the menu", !ctl.handlePickKey(keyCode: 0, flags: [.command], characters: "q", isKey: true) && !ws.hasPicks)
    check("and the key that types a is Select all, wherever it is", ctl.handlePickKey(keyCode: 12, flags: [.command], characters: "a", isKey: true) && ws.hasPicks)
    ws.clearPicks()
    check("an upper case a (caps lock) is the same key", ctl.handlePickKey(keyCode: 0, flags: [.command], characters: "A", isKey: true) && ws.hasPicks)
    check("with no characters at all it is not taken", { ws.clearPicks(); return !ctl.handlePickKey(keyCode: 0, flags: [.command], characters: nil, isKey: true) && !ws.hasPicks }())
    ws.clearPicks()
    ws.selectAllShown()
    check("Shift-Esc is not taken", !ctl.handlePickKey(keyCode: 53, flags: [.shift], isKey: true) && ws.hasPicks)
    ws.clearPicks()

    ws.open(item: a)
    check("Cmd-A is not taken on an item's page", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.closeItem()
    ws.mode = .themes
    check("Cmd-A is not taken on Themes", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.mode = .arrange
    check("Cmd-A is not taken on Arrange", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.mode = .timeline
    ws.showSettings()
    check("Cmd-A is not taken in Settings", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.leaveSettings()
    ws.beginFreshNote(a)
    check("fixture: a note is open and the item's page is not", ws.noteEditingID != nil && !ws.showsItemPage && ws.canPick)
    check("Cmd-A is not taken while a note is being written", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.selectAllShown()
    check("and neither is Esc", !ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: true) && ws.hasPicks)
    ws.clearPicks(); ws.cancelNote()
    ws.noteFieldOpen = true
    check("Cmd-A is not taken while the Add note field is open", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.selectAllShown()
    check("and neither is Esc, which closes that field", !ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: true) && ws.hasPicks)
    ws.clearPicks(); ws.noteFieldOpen = false
    ws.select(project: nil)
    check("Cmd-A is not taken on the project grid", ws.showsProjectGrid && !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    ws.select(project: harbor)

    // A text box holding the keyboard keeps both keys, even with nothing typed in it.
    let box = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20)); box.isEditable = true
    ctl.window!.contentView!.addSubview(box)
    let took = ctl.window!.makeFirstResponder(box)
    ws.selectAllShown()
    check("fixture: a text box holds the keyboard", took && ctl.window!.firstResponder === box)
    check("Esc is left to a text box that holds the keyboard", !ctl.handlePickKey(keyCode: esc.code, flags: esc.flags, isKey: true) && ws.hasPicks)
    ws.clearPicks()
    check("and so is Cmd-A, which selects its text", !ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && !ws.hasPicks)
    box.isEditable = false
    check("a text view that cannot be edited does not hold them (the source rows)", ctl.handlePickKey(keyCode: cmdA.code, flags: cmdA.flags, characters: cmdA.chars, isKey: true) && ws.hasPicks)
    ws.clearPicks(); _ = ctl.window!.makeFirstResponder(nil); box.removeFromSuperview()

    // ---------- the bar ----------
    // It draws only while something is picked, and it draws through the shared glass surface, so it is glass on macOS 26 and later and the
    // material before that, like the zoom and mode controls. Drawn in the window's own view tree, so this is the real bar.
    LibraryGlass.forceFallback = true; LibraryGlass.resetRecord()
    ws.clearPicks(); libSpin(8)
    check("the bar is not drawn while nothing is picked", LibraryGlass.drawn["picks"] == nil, "\(LibraryGlass.drawn)")
    ws.selectAllShown(); libSpin(8)
    check("the bar is drawn once something is picked, through the shared surface", LibraryGlass.drawn["picks"] == .fallback, "\(LibraryGlass.drawn)")
    if #available(macOS 26.0, *) {
        LibraryGlass.forceFallback = false; LibraryGlass.resetRecord(); ws.clearPicks(); libSpin(6); ws.selectAllShown(); libSpin(8)
        check("on macOS 26 and later it is the system's glass", LibraryGlass.drawn["picks"] == .glass, "\(LibraryGlass.drawn)")
    } else { print("      picks bar: this Mac is older than macOS 26, so the glass branch was NOT run") }
    LibraryGlass.forceFallback = false; ws.clearPicks()

    // ---------- the suggestions that come with a subject ----------
    let now = rig.model.now()
    let plans = Words.Library.askSubjectSuggestions.map { AskPlan.make($0, aboutSet: true, now: now) }
    check("the three suggestions for chosen items are three different requests", Set(plans.map(\.intent.rawValue)).count == 3, plans.map(\.intent.rawValue).joined(separator: ", "))
    check("the story one asks for a story and the common one for what they share", plans[0].intent == .story && plans[2].intent == .common, plans.map(\.intent.rawValue).joined(separator: ", "))
    check("none of them names a day or sets a range", plans.allSatisfy { $0.range == nil })
    check("the project's suggestions are not the same words", Set(Words.Library.askSuggestions).isDisjoint(with: Set(Words.Library.askSubjectSuggestions)))
}
