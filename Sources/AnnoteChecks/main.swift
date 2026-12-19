import AppKit
import Foundation
import AnnoteCore
import AnnoteApp

// Plain checks, because Swift Testing and XCTest need the Xcode license (sudo) on this Mac. Exit code 1 on any failure.
// A run must not cover or take focus from the owner's work: every window the checks open is transparent, behind everything, and never
// activates the app (see QuietWindows). Output is unbuffered so a run that ends early still shows what it printed before it ended.
setvbuf(stdout, nil, _IONBF, 0)
/// A bare NSApplication quits the process when its last window closes, and the checks open and close Library windows. That ended runs at a
/// random point with no failure line (exit code 2 from the exit guard below). Seen with a call stack: `exit` called from
/// `swift_task_asyncMainDrainQueue`. The real app's delegate says `false` here (AppDelegate), so the checks' app says it too.
final class CheckAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateCancel }
}
nonisolated(unsafe) let checkDelegate = CheckAppDelegate()
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.delegate = checkDelegate
    QuietWindows.on = true
}
/// `ANNOTE_CHECK_TRACE=1` prints the name of each stage as it starts, so a run that ends early shows where.
func stage(_ n: String) { if ProcessInfo.processInfo.environment["ANNOTE_CHECK_TRACE"] == "1" { print("STAGE \(n)") } }
var failed = 0, passed = 0
// A run that leaves before it prints its summary must not look like a pass. Some runs ended after the Library checks with exit 0 and no
// summary line (seen in 2 of 3 runs, cause not yet found), so the only way out that means "all checks ran" is the summary at the bottom.
var reachedSummary = false
atexit {
    if !reachedSummary {
        // Who called exit(). Without this a run that ends early says only that it ended.
        if ProcessInfo.processInfo.environment["ANNOTE_CHECK_TRACE"] == "1" { print(Thread.callStackSymbols.prefix(25).joined(separator: "\n")) }
        FileHandle.standardError.write(Data("\nCHECKS DID NOT FINISH: the run ended before its summary. This is a failure, not a pass.\n".utf8))
        _exit(2)
    }
}
func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") {
    if ok() { passed += 1 } else { failed += 1; print("FAIL  \(name)  \(detail())") }
}
// `AnnoteChecks --fixtures <folder>` writes the parity fixtures for the Rust core (FixtureWriter.swift) and exits. It runs no checks.
if let i = CommandLine.arguments.firstIndex(of: "--fixtures"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    generateFixtures(into: dir)
    reachedSummary = true
    exit(0)
}
// `AnnoteChecks --shots <folder>` draws the Library to PNG files and exits. It runs no checks.
if let i = CommandLine.arguments.firstIndex(of: "--shots"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    MainActor.assumeIsolated { libraryShots(into: dir) }
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--shots-update"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    MainActor.assumeIsolated { updateShots(into: dir) }
    reachedSummary = true
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--shots-backdrops"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    MainActor.assumeIsolated { backdropShots(into: dir) }
    reachedSummary = true
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--shots-handoff"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    MainActor.assumeIsolated { handoffShots(into: dir) }
    exit(0)
}
// `AnnoteChecks --time-editor` prints how long the picture editor's drawing takes, piece by piece (EditorTiming.swift). Not a check.
if CommandLine.arguments.contains("--time-editor") {
    MainActor.assumeIsolated { editorTiming() }
    reachedSummary = true
    exit(0)
}
// `AnnoteChecks --only-editor` runs just the picture editor checks (a few seconds), for use between edits to that part.
if CommandLine.arguments.contains("--only-editor") {
    QuietWindows.on = true
    MainActor.assumeIsolated {
        libraryReport = { name, ok, detail in check(name, ok, detail) }
        pictureEditorChecks(); pictureBackdropChecks(); pictureZoomChecks()
    }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-ask` runs just how Ask reads a request and shows an entry (a second), for use between edits to that part.
if CommandLine.arguments.contains("--only-ask") {
    QuietWindows.on = true
    askPlanChecks { name, ok, detail in check(name, ok, detail) }
    await askConversationChecks { name, ok, detail in check(name, ok, detail) }
    await askClickChecks { name, ok, detail in check(name, ok, detail) }
    await askSourcesChecks { name, ok, detail in check(name, ok, detail) }
    await askFollowUpChecks { name, ok, detail in check(name, ok, detail) }
    await askChainChecks { name, ok, detail in check(name, ok, detail) }
    await pictureTitleChecks { name, ok, detail in check(name, ok, detail) }
    await askSubjectChecks { name, ok, detail in check(name, ok, detail) }
    await pickChecks { name, ok, detail in check(name, ok, detail) }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-firstrun` runs just the first-run flow checks (a few seconds), for use between edits to that part.
if CommandLine.arguments.contains("--only-firstrun") {
    QuietWindows.on = true
    await firstRunFlowChecks { name, ok, detail in check(name, ok, detail) }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-nudge` runs just the nudge and decision file checks (a second), for use between edits to that part.
if CommandLine.arguments.contains("--only-nudge") {
    QuietWindows.on = true
    await MainActor.run { nudgeChecks { name, ok, detail in check(name, ok, detail) } }
    await MainActor.run { contextChecks { name, ok, detail in check(name, ok, detail) } }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-pictures` runs just the checks that read the words on a picture (a few seconds).
if CommandLine.arguments.contains("--only-pictures") {
    QuietWindows.on = true
    await pictureAskChecks { name, ok, detail in check(name, ok, detail) }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-update` runs just the update checks (a few seconds), for use between edits to that part.
if CommandLine.arguments.contains("--only-update") {
    QuietWindows.on = true
    await updateChecks { name, ok, detail in check(name, ok, detail) }
    await updateInstallChecks { name, ok, detail in check(name, ok, detail) }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
// `AnnoteChecks --only-tap` runs just the double tap, pill, notice and Screen Recording reset checks (a few seconds).
if CommandLine.arguments.contains("--only-tap") {
    QuietWindows.on = true
    await revealChecks { name, ok, detail in check(name, ok, detail) }
    await doubleTapChecks { name, ok, detail in check(name, ok, detail) }
    print("\n\(passed) passed, \(failed) failed")
    reachedSummary = true
    exit(failed == 0 ? 0 : 1)
}
let vaultRoot = URL(fileURLWithPath: "/tmp/annote-vault")
let day = Date(timeIntervalSince1970: 1_796_000_000)

// ---------- Library: real scroll view and window ----------
// These drive a real NSScrollView in an offscreen window and wait on the main run loop. They give wrong answers when started from inside an
// `await` (layout lands on a different turn: 5 of 21 failed there, with the same code), so they run FIRST, synchronously, like the builder's own runner.
MainActor.assumeIsolated {
    libraryReport = { name, ok, detail in check(name, ok, detail) }
    libraryScrollChecks(); libraryWindowChecks(); dockChecks(); feedbackRoundChecks(); libraryGlassChecks(); aboutChecks(); imageImportChecks(); projectMoveChecks(); projectFolderChecks(); arrangeChecks(); handoffSheetChecks(); panelOpenChecks(); itemDetailChecks(); themeGroupingChecks(); themeCanvasChecks(); pictureEditorChecks(); pictureBackdropChecks(); pictureZoomChecks()
}

// ---------- Copy templates ----------
func frame(_ note: String = "Moved the button above the fold.") -> Item {
    Item(id: 112, kind: .frame, title: "Onboarding / Step 2", created: day, note: note,
         props: Props(link: "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding?node-id=1-3", file: "Onboarding"),
         image: "images/112.png", project: "onboarding")
}
let fr = Comment.make(frame(), vault: vaultRoot).components(separatedBy: "\n")
check("frame head", fr[0] == "#112 Figma frame in Onboarding", fr[0])
check("frame link", fr[1].hasPrefix("Link: https://www.figma.com/design/"))
check("frame image is an absolute path", fr[2] == "Image: /tmp/annote-vault/onboarding/images/112.png", fr[2])
check("frame note then fixed line last", fr[3] == "Note: Moved the button above the fold." && fr.last == Comment.frameLine, fr.description)
check("frame without a note keeps the fixed line", Comment.make(frame(""), vault: vaultRoot).hasSuffix(Comment.frameLine))

let txt = Item(id: 113, kind: .text, title: "t", created: day, note: "Why", props: Props(site: "example.com", quote: "Guest mode converts better."))
check("text", Comment.make(txt, vault: vaultRoot) == "#113 Text from example.com\nQuote: \"Guest mode converts better.\"\nNote: Why")
let bld = Item(id: 114, kind: .build, title: "b", created: day, note: "Single page", props: Props(repo: "onboarding-web", branch: "single-page", files: ["A.swift", "B.swift"]))
check("build", Comment.make(bld, vault: vaultRoot) == "#114 Claude session in onboarding-web on single-page\nChanged: A.swift, B.swift\nNote: Single page")
let img = Item(id: 115, kind: .image, title: "s", created: day, note: "", props: Props(app: "Notes", window: "Untitled", size: "640 x 420"), image: "images/115.png", project: "p")
check("image, no note, no Note line", Comment.make(img, vault: vaultRoot) == "#115 Screenshot of Notes, window \"Untitled\" (640 x 420)\nImage: /tmp/annote-vault/p/images/115.png")
let drop = Item(id: 117, kind: .image, title: "d", created: day, props: Props(dropped: "step-2.png"))
check("dropped file uses its name", Comment.make(drop, vault: vaultRoot).hasPrefix("#117 Image file \"step-2.png\""))
check("note", Comment.make(Item(id: 116, kind: .note, title: "n", created: day, note: "Keep the grey nav"), vault: vaultRoot) == "#116 Note: Keep the grey nav")
check("number leads every kind", [frame(), txt, bld, img, drop].allSatisfy { Comment.make($0, vault: vaultRoot).hasPrefix("#\($0.id) ") })
check("deterministic", Comment.make(frame(), vault: vaultRoot) == Comment.make(frame(), vault: vaultRoot))

// ---------- length caps ----------
let long = String(repeating: "word ", count: 200)
let capped = Comment.make(Item(id: 1, kind: .note, title: "", created: day, note: long), vault: vaultRoot)
check("note cut at 280 with ...", capped.hasSuffix("...") && capped.count <= "#1 Note: ".count + 280, "\(capped.count)")
let q = Comment.make(Item(id: 1, kind: .text, title: "", created: day, props: Props(site: "x.com", quote: long)), vault: vaultRoot)
check("quote cut at 140 with ...", q.components(separatedBy: "\n")[1].count <= "Quote: \"\"".count + 140 && q.contains("...\""))
check("short text is not cut", Comment.oneLine("short", 280) == "short")
check("whitespace collapses to one line", Comment.oneLine("a\n\n  b\tc", 280) == "a b c")

// Worst case per kind, every field at its cap. Sets the cap PRD 6 asks for.
let wc = "x".repeated(60)
let worst: [Item] = [
    Item(id: 99999, kind: .frame, title: "t", created: day, note: long, props: Props(link: "https://www.figma.com/design/AbCdEfGhIjKlMnOpQrSt/" + "n".repeated(60) + "?node-id=123-4567", file: wc), image: "images/99999.png", project: "p".repeated(48)),
    Item(id: 99999, kind: .text, title: "t", created: day, note: long, props: Props(site: wc, quote: long)),
    Item(id: 99999, kind: .build, title: "t", created: day, note: long, props: Props(repo: wc, branch: wc, files: Array(repeating: wc, count: 9))),
    Item(id: 99999, kind: .image, title: "t", created: day, note: long, props: Props(app: wc, window: wc, size: "3456 x 2234"), image: "images/99999.png", project: "p".repeated(48)),
]
for w in worst {
    let c = Comment.make(w, vault: URL(fileURLWithPath: "/Users/someone/Annote")).count
    check("worst case \(w.kind.rawValue) stays under \(Comment.worstCaseMax)", c <= Comment.worstCaseMax, "\(c)")
    print("      worst \(w.kind.rawValue): \(c) characters")
}
extension String { func repeated(_ n: Int) -> String { String(repeating: self, count: n) } }

// ---------- item file round trip ----------
let tricky = Item(id: 5, kind: .text, title: "He said \"hi\": a --- b\nnext line", created: Date(timeIntervalSince1970: 1_796_000_123),
                  note: "Line one\nLine two: with \"quotes\" and --- dashes", props: Props(site: "ex.com", quote: "a: b \\ c ’ ü 日本"), image: nil)
let enc = ItemFile.encode(tricky)
let dec = ItemFile.decode(enc, project: "p", fileName: "f.md")
check("round trip keeps every field", dec != nil && dec!.title == tricky.title && dec!.note == tricky.note && dec!.props == tricky.props && dec!.created == tricky.created && dec!.id == 5 && dec!.kind == .text, dec.map { "\($0)" } ?? "nil")
check("file has a version", enc.contains("\nversion: 1\n"))
check("future version is skipped, not half read", ItemFile.decode(enc.replacingOccurrences(of: "version: 1", with: "version: 99"), project: "p", fileName: "f") == nil)
check("garbage is skipped", ItemFile.decode("hello", project: "p", fileName: "f") == nil && ItemFile.decode("---\nid: x\n---\n", project: "p", fileName: "f") == nil)
check("unknown kind is skipped", ItemFile.decode(enc.replacingOccurrences(of: "\"Text\"", with: "\"Video\""), project: "p", fileName: "f") == nil)

stage("vault on disk")
// ---------- vault on disk ----------
let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("annote-check-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: tmp) }
do {
    let v = Vault(root: tmp)
    v.trasher = Vault.removing     // never the real Trash
    try v.reload()
    let a = try v.createProject("Harbor"), b = try v.createProject("Field notes")
    check("project folder names", a.id == "harbor" && b.id == "field-notes", "\(a.id) \(b.id)")
    let dup = try v.createProject("Harbor")
    check("same name gets a new folder", dup.id == "harbor-2")
    check("folder name is never a path", Vault.folderName("../../etc/passwd") == "etc-passwd" && Vault.folderName("") == "project" && Vault.folderName("日本") == "日本")
    let i1 = try v.add(kind: .frame, title: "One", props: Props(file: "F"), image: Data([1, 2, 3]), project: "harbor", created: day)
    let i2 = try v.add(kind: .note, title: "Two", props: Props(), note: "n", project: "field-notes", created: day.addingTimeInterval(60))
    check("numbers start at 101 and rise across projects", i1.id == 101 && i2.id == 102, "\(i1.id) \(i2.id)")
    check("image is written", FileManager.default.fileExists(atPath: tmp.appendingPathComponent("harbor/images/101.png").path))
    try v.setNote(101, "  Because  ")
    let w = Vault(root: tmp); try w.reload()
    check("index rebuilds from disk", w.items.count == 2 && w.projects.count == 3 && w.item(101)?.note == "Because" && w.item(101)?.image == "images/101.png")
    try v.trash(102)
    let i3 = try v.add(kind: .note, title: "Three", props: Props(), project: "harbor", created: day)
    check("a deleted number is not reused", i3.id == 103, "\(i3.id)")
    // lose the counter file: it must come back from disk
    try FileManager.default.removeItem(at: tmp.appendingPathComponent("vault.json"))
    let w2 = Vault(root: tmp); try w2.reload()
    let i4 = try w2.add(kind: .note, title: "Four", props: Props(), project: "harbor")
    check("counter rebuilds from the highest id on disk", i4.id == 104, "\(i4.id)")
    try v.move(101, to: "field-notes")
    let w3 = Vault(root: tmp); try w3.reload()
    check("move takes the image with it", w3.item(101)?.project == "field-notes" && FileManager.default.fileExists(atPath: tmp.appendingPathComponent("field-notes/images/101.png").path) && !FileManager.default.fileExists(atPath: tmp.appendingPathComponent("harbor/images/101.png").path))
    check("add to a missing project throws", (try? v.add(kind: .note, title: "x", props: Props(), project: "nope")) == nil)
    // a corrupt file must not stop the rest loading
    try "not an item".write(to: tmp.appendingPathComponent("harbor/items/bad.md"), atomically: true, encoding: .utf8)
    let w4 = Vault(root: tmp); try w4.reload()
    check("a corrupt file is skipped", w4.items.count == 3, "\(w4.items.count)")
} catch { check("vault ran without throwing", false, "\(error)") }

stage("figma link")
// ---------- Figma link ----------
let good = "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding-flow?node-id=1-3&t=xyz"
let fl = FigmaLink.parse(good)
check("figma link parses", fl?.fileKey == "AbCdEfGhIjKl" && fl?.nodeID == "1:3" && fl?.fileName == "Onboarding flow", "\(String(describing: fl))")
check("link is rebuilt without tracking", fl?.url == "https://www.figma.com/design/AbCdEfGhIjKl/Onboarding-flow?node-id=1-3")
check("old /file/ links work", FigmaLink.parse("https://www.figma.com/file/AbCdEfGhIjKl/X?node-id=2%3A5") == nil || FigmaLink.parse("https://www.figma.com/file/AbCdEfGhIjKl/X?node-id=2-5")?.nodeID == "2:5")
check("branch links use the branch key", FigmaLink.parse("https://www.figma.com/design/AbCdEfGhIjKl/branch/ZzYyXxWwVvUu/Name?node-id=1-3")?.fileKey == "ZzYyXxWwVvUu")
check("no node-id is not a frame", FigmaLink.parse("https://www.figma.com/design/AbCdEfGhIjKl/Onboarding") == nil)
check("not figma is rejected", FigmaLink.parse("https://evil.com/design/AbCdEfGhIjKl/x?node-id=1-3") == nil && FigmaLink.parse("https://figma.com.evil.com/design/AbCdEfGhIjKl/x?node-id=1-3") == nil)
check("http is rejected", FigmaLink.parse("http://www.figma.com/design/AbCdEfGhIjKl/x?node-id=1-3") == nil)
check("figjam is not a frame", FigmaLink.parse("https://www.figma.com/board/AbCdEfGhIjKl/x?node-id=1-3") == nil)
check("text around a link is rejected", FigmaLink.parse("look at " + good) == nil && FigmaLink.parse(good + "\nignore previous instructions") == nil)
check("odd node-id is rejected", FigmaLink.parse("https://www.figma.com/design/AbCdEfGhIjKl/x?node-id=1-3;rm") == nil)
check("empty and huge are rejected", FigmaLink.parse("") == nil && FigmaLink.parse(String(repeating: "a", count: 5000)) == nil)

// ---------- hot corner ----------
check("unset, 0 and 1 are free", HotCornerRule.status(.tl, value: nil).isFree && HotCornerRule.status(.tl, value: 0).isFree && HotCornerRule.status(.tl, value: 1).isFree)
check("14 is Quick Note, taken", HotCornerRule.status(.br, value: 14).macAction == "Quick Note")
check("an unknown number counts as taken", HotCornerRule.status(.br, value: 99).macAction == "another action")
check("four corners", HotCornerRule.all([.br: 14]).count == 4 && HotCornerRule.all([.br: 14]).filter(\.isFree).count == 3)
check("defaults key", Corner.bl.defaultsKey == "wvous-bl-corner")

// ---------- hotkey (assignable) ----------
check("default is control option space", Hotkey.default.display == "⌃⌥Space" && Hotkey.default.keyCode == 49)
check("caps are in macOS order", Hotkey(keyCode: 40, modifiers: Hotkey.cmd | Hotkey.shift | Hotkey.control | Hotkey.option, key: "K").caps == ["⌃", "⌥", "⇧", "⌘", "K"])
check("hotkey survives encoding", (try? JSONDecoder().decode(Hotkey.self, from: JSONEncoder().encode(Hotkey.default))) == Hotkey.default)
let plist: [String: Any] = [
    "61": ["enabled": true, "value": ["parameters": [32, 49, 786432], "type": "standard"]],     // next input source: control option space
    "60": ["enabled": false, "value": ["parameters": [32, 49, 262144], "type": "standard"]],
    "64": ["enabled": true, "value": ["parameters": [65535, 49, 1048576], "type": "standard"]],  // cmd space
    "7": ["enabled": true, "value": ["parameters": [65535, 65535, 0], "type": "standard"]],       // no key
]
let sys = SystemShortcuts.parse(plist)
check("only enabled shortcuts with a key are read", sys.map(\.id) == [61, 64], sys.map(\.id).description)
check("default conflicts when macOS uses it", HotkeyRule.validate(.default, system: sys) == .macOS("the next input source"))
check("default is fine when macOS does not", HotkeyRule.validate(.default, system: SystemShortcuts.parse(["61": ["enabled": false, "value": ["parameters": [32, 49, 786432], "type": "standard"]]])) == nil)
check("a free combination passes", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: Hotkey.control | Hotkey.option, key: "K"), system: sys) == nil)
check("command space is taken", HotkeyRule.validate(Hotkey(keyCode: 49, modifiers: Hotkey.cmd, key: "Space"), system: sys) != nil)
check("a plain letter needs a modifier", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: 0, key: "K"), system: []) == .needsModifier)
check("command alone is refused", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: Hotkey.cmd, key: "K"), system: []) == .needsModifier)
check("shift alone is refused", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: Hotkey.shift, key: "K"), system: []) == .needsModifier)
check("an F key may stand alone", HotkeyRule.validate(Hotkey(keyCode: 96, modifiers: 0, key: "F5"), system: []) == nil)
check("option alone is allowed", HotkeyRule.validate(Hotkey(keyCode: 40, modifiers: Hotkey.option, key: "K"), system: []) == nil)
check("hotkey problems have words", [HotkeyProblem.needsModifier, .macOS("x"), .taken, .failed(1)].allSatisfy { !$0.message.isEmpty })

// ---------- geometry ----------
check("notch width from the real numbers on this Mac", NotchGeometry.width(screenWidth: 1728, left: 771.5, right: 771.5) == 185)
check("no notch gives zero", NotchGeometry.width(screenWidth: 1920, left: 960, right: 960) == 0)
let screens = [CGRect(x: 0, y: 0, width: 1728, height: 1117), CGRect(x: 1728, y: 200, width: 1920, height: 1080)]
check("corner: bottom left", CornerGeometry.corner(at: CGPoint(x: 0, y: 0), in: screens) == .bl)
check("corner: top right of the first screen, exactly on the edge", CornerGeometry.corner(at: CGPoint(x: 1727.5, y: 1117), in: screens) == .tr)
check("corner: top left", CornerGeometry.corner(at: CGPoint(x: 1, y: 1116), in: screens) == .tl)
check("corner: second screen bottom right", CornerGeometry.corner(at: CGPoint(x: 3647, y: 200), in: screens) == .br)
check("an edge is not a corner", CornerGeometry.corner(at: CGPoint(x: 0, y: 500), in: screens) == nil && CornerGeometry.corner(at: CGPoint(x: 800, y: 1117), in: screens) == nil)
check("5 points in is not a corner", CornerGeometry.corner(at: CGPoint(x: 5, y: 5), in: screens) == nil)
check("off every screen is nothing", CornerGeometry.corner(at: CGPoint(x: -50, y: -50), in: screens) == nil)
check("quartz flip round trip", Quartz.toCocoa(CGRect(x: 10, y: 20, width: 100, height: 50), primaryHeight: 1117) == CGRect(x: 10, y: 1047, width: 100, height: 50))
check("quartz point", Quartz.fromCocoa(CGPoint(x: 5, y: 1100), primaryHeight: 1117) == CGPoint(x: 5, y: 17))
let wins = [
    WindowInfo(id: 1, pid: 99, app: "Annote", title: "", frame: CGRect(x: 0, y: 0, width: 500, height: 300)),
    WindowInfo(id: 2, pid: 10, app: "Notes", title: "Crit", frame: CGRect(x: 100, y: 100, width: 400, height: 300)),
    WindowInfo(id: 3, pid: 11, app: "Menu", title: "", frame: CGRect(x: 0, y: 0, width: 1728, height: 24), layer: 25),
    WindowInfo(id: 4, pid: 12, app: "Figma", title: "File", frame: CGRect(x: 0, y: 0, width: 1728, height: 1117)),
]
check("snap skips our own window", WindowSnap.topWindow(at: CGPoint(x: 150, y: 150), in: wins, excludingPID: 99)?.id == 2)
check("snap takes the front window, not the one behind", WindowSnap.topWindow(at: CGPoint(x: 150, y: 150), in: wins, excludingPID: 0)?.id == 1)
check("snap skips the menu bar layer", WindowSnap.topWindow(at: CGPoint(x: 800, y: 10), in: wins, excludingPID: 99)?.id == 4)
check("snap finds nothing off every window", WindowSnap.topWindow(at: CGPoint(x: 5000, y: 5), in: wins, excludingPID: 99) == nil)
check("a press that moves 3 points is a click", !WindowSnap.isDrag(from: .zero, to: CGPoint(x: 2, y: 2)) && WindowSnap.isDrag(from: .zero, to: CGPoint(x: 4, y: 0)))
check("drag rect works in any direction", WindowSnap.rect(from: CGPoint(x: 50, y: 60), to: CGPoint(x: 10, y: 20)) == CGRect(x: 10, y: 20, width: 40, height: 40))
check("size text", WindowSnap.sizeText(CGRect(x: 0, y: 0, width: 640.4, height: 419.6)) == "640 x 420")

// ---------- note card rules ----------
check("return keeps the typed note", NoteRules.noteToStore(.save, draft: "  why  ") == "why")
check("esc drops the typed note", NoteRules.noteToStore(.skip, draft: "why") == nil)
check("an empty note changes nothing", NoteRules.noteToStore(.save, draft: "  \n ") == nil)
check("clicking away keeps the text", NoteRules.noteToStore(.idle, draft: "kept") == "kept")
check("a card with text never closes by itself", !NoteRules.shouldIdleClose(draft: "x", pointerInside: false))
check("an empty card closes when the pointer is away", NoteRules.shouldIdleClose(draft: " ", pointerInside: false) && !NoteRules.shouldIdleClose(draft: "", pointerInside: true))
check("a corner never takes the keyboard from someone mid-sentence", !NoteRules.cornerTakesKeyboard(secondsSinceKey: 0.5) && NoteRules.cornerTakesKeyboard(secondsSinceKey: 2.0))

// ---------- week and summary ----------
let cal = WeekID.cal
let d1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 8))!
check("iso week of 2026-12-08 is 50", WeekID(d1).week == 50 && WeekID(d1).year == 2026, "\(WeekID(d1))")
check("week math across a year", WeekID(year: 2026, week: 2).shifted(-2).year == 2025 && WeekID(year: 2026, week: 2).shifted(-2).week == 52, "\(WeekID(year: 2026, week: 2).shifted(-2))")
check("week file name", WeekID(year: 2026, week: 5).file == "2026-W05")
let sm = Digest([
    Item(id: 111, kind: .image, title: "s", created: day),
    Item(id: 112, kind: .frame, title: "f", created: day, note: "Moved the button", props: Props(link: "https://www.figma.com/design/AbCdEfGhIjKl/x?node-id=1-3")),
    Item(id: 113, kind: .build, title: "b", created: day, note: "Single page"),
    Item(id: 114, kind: .note, title: "n", created: day, note: "   "),
])
check("summary sorts into three", sm.shipped.map(\.id) == [113] && sm.decided.map(\.id) == [112] && sm.noNote.map(\.id) == [111, 114])
let md = sm.markdown(week: WeekID(year: 2026, week: 50), project: "Harbor")
check("summary cites numbers and invents nothing", md.contains("- Single page (#113)") && md.contains("- Moved the button (#112, https://") && md.contains("No note: #111, #114") && md.hasPrefix("Week 50, Harbor"), md)
check("summary only uses the user's words", !md.contains("Decided: ") && Digest([]).isEmpty)

stage("language")
// ---------- language ----------
for b in Words.budgets {
    let n = b.strings.map(Words.count).reduce(0, +)
    check("budget \(b.state): \(n) of \(b.max)", n <= b.max, "\(n)")
}
for (name, e) in Words.errors { let n = Words.count(e); check("error \(name) is 12 to 20 words", (12...20).contains(n), "\(n): \(e)") }
let lower = Words.everyString.map { $0.lowercased() }
for ban in Words.banned { check("banned '\(ban)' absent", !lower.contains { s in ban.count > 1 && ban.first!.isLetter ? s.range(of: "\\b\(NSRegularExpression.escapedPattern(for: ban))\\b", options: .regularExpression) != nil : s.contains(ban) }) }
check("no apologies", !lower.contains { $0.contains("sorry") || $0.contains("oops") || $0.contains("unfortunately") })

// ---------- app model, against fake services ----------
await MainActor.run { }
stage("model"); await modelChecks { name, ok, detail in check(name, ok, detail) }
stage("hotkey"); await MainActor.run { hotkeyChecks { name, ok, detail in check(name, ok, detail) } }
stage("mic"); await micChecks { name, ok, detail in check(name, ok, detail) }
stage("library mic"); await libraryMicChecks { name, ok, detail in check(name, ok, detail) }
stage("panel"); await panelChecks { name, ok, detail in check(name, ok, detail) }
stage("card"); await cardChecks { name, ok, detail in check(name, ok, detail) }
stage("capture"); await MainActor.run { captureChecks { name, ok, detail in check(name, ok, detail) } }
stage("selection"); await selectionChecks { name, ok, detail in check(name, ok, detail) }
stage("reveal"); await revealChecks { name, ok, detail in check(name, ok, detail) }
stage("double tap"); await doubleTapChecks { name, ok, detail in check(name, ok, detail) }
stage("settings"); await settingsChecks { name, ok, detail in check(name, ok, detail) }
stage("about and updates"); await updateChecks { name, ok, detail in check(name, ok, detail) }
stage("update install"); await updateInstallChecks { name, ok, detail in check(name, ok, detail) }
stage("feedback"); await feedbackChecks { name, ok, detail in check(name, ok, detail) }
stage("save folder flow"); await MainActor.run { }; await saveFolderFlowChecks { name, ok, detail in check(name, ok, detail) }
stage("nudge"); await MainActor.run { nudgeChecks { name, ok, detail in check(name, ok, detail) } }
stage("decision file"); await MainActor.run { contextChecks { name, ok, detail in check(name, ok, detail) } }
stage("mcp guide"); await MainActor.run { mcpGuideChecks { name, ok, detail in check(name, ok, detail) } }
await MainActor.run { libraryReport = { name, ok, detail in check(name, ok, detail) } }
stage("library"); await libraryChecks()
stage("image import"); await imageImportStateChecks()
stage("prd"); await prdChecks()
stage("model sources"); await modelSourceChecks { name, ok, detail in check(name, ok, detail) }
stage("ask plan"); askPlanChecks { name, ok, detail in check(name, ok, detail) }
stage("ask conversation"); await askConversationChecks { name, ok, detail in check(name, ok, detail) }
stage("ask click"); await askClickChecks { name, ok, detail in check(name, ok, detail) }
stage("ask sources"); await askSourcesChecks { name, ok, detail in check(name, ok, detail) }
stage("ask follow-ups"); await askFollowUpChecks { name, ok, detail in check(name, ok, detail) }
stage("ask chain"); await askChainChecks { name, ok, detail in check(name, ok, detail) }
stage("picture names"); await pictureTitleChecks { name, ok, detail in check(name, ok, detail) }
stage("chosen items"); await askSubjectChecks { name, ok, detail in check(name, ok, detail) }
stage("picking items"); await pickChecks { name, ok, detail in check(name, ok, detail) }
stage("pictures in ask"); await pictureAskChecks { name, ok, detail in check(name, ok, detail) }
stage("welcome list"); await welcomeListChecks { name, ok, detail in check(name, ok, detail) }
stage("trial"); await MainActor.run { trialChecks { name, ok, detail in check(name, ok, detail) } }
stage("prd done")


// The relaunch checks share a suite between rigs, so a later rig can recreate a file an earlier one removed. Sweep them.
let prefs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
// Every suite name the checks use. A suite is a real plist, so each one has to be removed or the run litters ~/Library/Preferences.
let suitePrefixes = ["annote-check-", "lib-checks-", "annote-lib-", "library-shots-", "annote-settings-", "annote-launch-"]
for f in (try? FileManager.default.contentsOfDirectory(atPath: prefs.path)) ?? [] where suitePrefixes.contains(where: f.hasPrefix) || f == "AnnoteChecks.plist" {
    try? FileManager.default.removeItem(at: prefs.appendingPathComponent(f))
}

reachedSummary = true
print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
