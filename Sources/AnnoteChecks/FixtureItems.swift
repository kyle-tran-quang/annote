import Foundation
import CoreGraphics
@testable import AnnoteCore

// Fixtures: item files, Copy comments, Summary, Figma links. Inputs are written out in each case. Swift's answer is `expected`.

func fixtureItemFiles(_ w: FixtureWriter) {
    let t0 = FX.at(2026, 12, 14, 9, 30, 5)
    func it(_ id: Int, _ kind: Kind, title: String = "T", note: String = "", props: Props = Props(), image: String? = nil, starred: Bool = false, edited: String? = nil) -> Item {
        Item(id: id, kind: kind, title: title, created: t0, note: note, props: props, image: image, project: "p", fileName: "f.md", starred: starred, edited: edited)
    }
    // ---- encode: an item in, the file's text out. Byte for byte. ----
    let weird = "Quote \" and \\ back, slash / here, tab\t, newline\nline two, ---, colon: ok, é, \u{1F600}, \u{0001}, \u{2028}, \u{7F}"
    let encodeItems: [(String, Item)] = [
        ("v1-note-empty", it(101, .note)),
        ("v1-note-simple", it(102, .note, title: "Cut the tour", note: "Three steps, not seven.")),
        ("v1-frame", it(103, .frame, title: "Figma frame", props: Props(link: "https://www.figma.com/design/AbCdEf1234567/Mock-up?node-id=1-3", file: "Mock up"), image: "images/103.png")),
        ("v1-text", it(104, .text, props: Props(site: "example.com", quote: "A \"quoted\" line"))),
        ("v1-build", it(105, .build, props: Props(repo: "annote", branch: "main", files: ["a.swift", "b/c.swift"]))),
        ("v1-image", it(106, .image, props: Props(app: "Safari", window: "Docs", size: "1,586 x 1,026"), image: "images/106.png")),
        ("v1-image-dropped", it(107, .image, props: Props(dropped: "Mock up v2.png"), image: "images/107.png")),
        ("v2-starred", it(108, .note, note: "Starred", starred: true)),
        ("v3-edited", it(109, .image, image: "images/109.png", edited: "images/109-edit-0a1b2c3d.png")),
        ("v3-edited-starred", it(110, .image, image: "images/110.png", starred: true, edited: "images/110-edit-ffffffff.png")),
        ("weird-characters", it(111, .note, title: weird, note: weird)),
        ("big-id", it(1234567, .note, note: "n")),
        ("all-props", it(112, .frame, props: Props(link: "l", file: "f", repo: "r", branch: "b", files: [], site: "s", quote: "q", app: "a", window: "w", size: "z", dropped: "d"))),
    ]
    var enc: [[String: Any]] = []
    for (name, item) in encodeItems {
        let text = ItemFile.encode(item)
        enc.append(FX.kase(name, FX.item(item), ["text": text, "version": ItemFile.version(of: item)]))
        w.text("item-file/encode/\(name).md", text)
    }
    w.json("item-file/encode.json", ["note": "Item in, file text out. Byte for byte. `fileName` and `project` are not written to the file.", "cases": enc])

    // ---- decode: file text in, item out (or null: the file is skipped). ----
    func file(version: Any?, extra: [String] = [], id: String = "id: 120", kind: String = "kind: \"Note\"", created: String = "created: \"2026-12-14T09:30:05Z\"", body: String = "") -> String {
        var l = ["---"]
        if let v = version { l.append("version: \(v)") }
        l += [id, kind, "title: \"T\"", created, "note: \"n\"", "props: {}"] + extra + ["---", body]
        return l.joined(separator: "\n")
    }
    let decodeInputs: [(String, String)] = [
        ("v1-plain", file(version: 1)),
        ("v1-stray-starred-ignored", file(version: 1, extra: ["starred: true"])),
        ("v1-stray-edited-ignored", file(version: 1, extra: ["image: \"images/120.png\"", "edited: \"images/120-edit-0a1b2c3d.png\""])),
        ("v2-starred", file(version: 2, extra: ["starred: true"])),
        ("v2-not-starred", file(version: 2)),
        ("v2-starred-false", file(version: 2, extra: ["starred: false"])),
        ("v2-stray-edited-ignored", file(version: 2, extra: ["starred: true", "image: \"images/120.png\"", "edited: \"images/120-edit-0a1b2c3d.png\""])),
        ("v3-edited", file(version: 3, extra: ["image: \"images/120.png\"", "edited: \"images/120-edit-0a1b2c3d.png\""])),
        ("v3-edited-and-starred", file(version: 3, extra: ["image: \"images/120.png\"", "edited: \"images/120-edit-0a1b2c3d.png\"", "starred: true"])),
        ("v3-edited-bad-path-dropped", file(version: 3, extra: ["image: \"images/120.png\"", "edited: \"../x.png\""])),
        ("v3-edited-upper-hex-dropped", file(version: 3, extra: ["edited: \"images/120-edit-0A1B2C3D.png\""])),
        ("v3-edited-short-hex-dropped", file(version: 3, extra: ["edited: \"images/120-edit-0a1b2c3.png\""])),
        ("v3-edited-no-id-dropped", file(version: 3, extra: ["edited: \"images/-edit-0a1b2c3d.png\""])),
        ("v3-edited-wrong-type-dropped", file(version: 3, extra: ["edited: 7"])),
        ("v4-skipped", file(version: 4)),
        ("v99-skipped", file(version: 99)),
        ("version-missing-skipped", file(version: nil)),
        ("version-string-skipped", file(version: "\"1\"")),
        ("version-zero-read", file(version: 0)),
        ("version-negative-read", file(version: -1)),
        ("id-missing-skipped", file(version: 1, id: "idx: 1")),
        ("id-string-skipped", file(version: 1, id: "id: \"120\"")),
        ("kind-unknown-skipped", file(version: 1, kind: "kind: \"Video\"")),
        ("kind-lowercase-skipped", file(version: 1, kind: "kind: \"note\"")),
        ("created-bad-skipped", file(version: 1, created: "created: \"yesterday\"")),
        ("created-with-offset", file(version: 1, created: "created: \"2026-12-14T09:30:05+02:00\"")),
        ("created-fractional-skipped-or-read", file(version: 1, created: "created: \"2026-12-14T09:30:05.250Z\"")),
        ("created-date-only-skipped", file(version: 1, created: "created: \"2026-12-14\"")),
        ("body-ignored", file(version: 1, body: "Anything here is not read.\n---\nversion: 99")),
        ("unknown-keys-ignored", file(version: 1, extra: ["mood: \"happy\"", "tags: [1, 2]"])),
        ("props-unknown-keys-ignored", "---\nversion: 1\nid: 121\nkind: \"Frame\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"\"\nprops: {\"file\":\"F\",\"extra\":\"x\",\"files\":[\"a\"]}\n---\n"),
        ("props-wrong-type-gives-empty", "---\nversion: 1\nid: 122\nkind: \"Frame\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"\"\nprops: {\"file\": 5}\n---\n"),
        ("props-missing", "---\nversion: 1\nid: 123\nkind: \"Note\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"x\"\n---\n"),
        ("title-missing-empty", "---\nversion: 1\nid: 124\nkind: \"Note\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"x\"\nprops: {}\n---\n"),
        ("title-wrong-type-empty", "---\nversion: 1\nid: 125\nkind: \"Note\"\ntitle: 5\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"x\"\nprops: {}\n---\n"),
        ("note-escapes", "---\nversion: 1\nid: 126\nkind: \"Note\"\ntitle: \"A\\u00e9\\n\\\"q\\\"\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"line\\none \\u2028 --- : x\"\nprops: {}\n---\n"),
        ("unterminated-frontmatter-skipped", "---\nversion: 1\nid: 127\nkind: \"Note\"\n"),
        ("no-frontmatter-skipped", "version: 1\nid: 128\n"),
        ("empty-skipped", ""),
        ("crlf-line-endings", "---\r\nversion: 1\r\nid: 129\r\nkind: \"Note\"\r\ntitle: \"T\"\r\ncreated: \"2026-12-14T09:30:05Z\"\r\nnote: \"n\"\r\nprops: {}\r\n---\r\n"),
        ("spaces-after-colon", "---\nversion:   1  \nid:130\nkind:\"Note\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"n\"\nprops: {}\n---\n"),
        ("bad-line-skipped-others-read", "---\nversion: 1\nthis line has no colon\nid: 131\nkind: \"Note\"\ntitle: not json\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"n\"\nprops: {}\n---\n"),
        ("duplicate-key-last-wins", "---\nversion: 1\nid: 132\nid: 133\nkind: \"Note\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"n\"\nprops: {}\n---\n"),
        ("id-float-whole", "---\nversion: 1\nid: 134.0\nkind: \"Note\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"n\"\nprops: {}\n---\n"),
        ("id-float-fraction-skipped", "---\nversion: 1\nid: 134.5\nkind: \"Note\"\ntitle: \"T\"\ncreated: \"2026-12-14T09:30:05Z\"\nnote: \"n\"\nprops: {}\n---\n"),
        ("starred-true-on-v3-without-edited", file(version: 3, extra: ["starred: true"])),
        ("starred-string-ignored", file(version: 2, extra: ["starred: \"true\""])),
    ]
    var dec: [[String: Any]] = []
    for (name, text) in decodeInputs {
        let item = ItemFile.decode(text, project: "p", fileName: "f.md")
        dec.append(FX.kase(name, ["text": text, "project": "p", "fileName": "f.md"], orNull(item.map(FX.item))))
    }
    w.json("item-file/decode.json", ["note": "File text in, item out. null means the file is skipped. `newest` is the highest version this build reads.", "newest": ItemFile.newest, "cases": dec])

    // ---- round trip: decode(encode(x)) == x. The Rust core must also hold this. ----
    var rt: [[String: Any]] = []
    for (name, item) in encodeItems {
        let back = ItemFile.decode(ItemFile.encode(item), project: item.project, fileName: item.fileName)
        rt.append(["name": name, "roundTrips": back == item])
    }
    w.json("item-file/roundtrip.json", ["note": "Every encode case read back. All true in Swift.", "cases": rt])

    // ---- the version an item is written as ----
    let versions: [[String: Any]] = [
        FX.kase("plain", ["starred": false, "edited": false], ItemFile.version(of: it(1, .note))),
        FX.kase("starred", ["starred": true, "edited": false], ItemFile.version(of: it(1, .note, starred: true))),
        FX.kase("edited", ["starred": false, "edited": true], ItemFile.version(of: it(1, .image, image: "images/1.png", edited: "images/1-edit-0a1b2c3d.png"))),
        FX.kase("edited and starred", ["starred": true, "edited": true], ItemFile.version(of: it(1, .image, image: "images/1.png", starred: true, edited: "images/1-edit-0a1b2c3d.png"))),
    ]
    w.json("item-file/version.json", ["cases": versions])
}

// MARK: Copy

func fixtureComment(_ w: FixtureWriter) {
    let t0 = FX.at(2026, 12, 14, 9, 30, 5)
    func it(_ id: Int, _ kind: Kind, note: String = "", props: Props = Props(), image: String? = nil, project: String = "harbor") -> Item {
        Item(id: id, kind: kind, title: "T", created: t0, note: note, props: props, image: image, project: project)
    }
    let vault = "/vault"
    let long = String(repeating: "word ", count: 80)               // 400 characters
    let longWord = String(repeating: "x", count: 400)
    let exact280 = String(repeating: "a", count: 280), exact281 = String(repeating: "a", count: 281)
    let exact140 = String(repeating: "q", count: 140), exact141 = String(repeating: "q", count: 141)
    let emoji = String(repeating: "\u{1F600}", count: 300)                                                       // one character each
    let family = String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", count: 300)                    // one grapheme, five scalars
    let combining = String(repeating: "e\u{0301}", count: 300)                                                   // one grapheme, two scalars
    let flags = String(repeating: "\u{1F1FA}\u{1F1F8}", count: 300)
    let cjk = String(repeating: "\u{65E5}\u{672C}", count: 200)
    let cases: [(String, Item)] = [
        ("note-simple", it(112, .note, note: "Cut the tour to three steps.")),
        ("note-empty", it(113, .note)),
        ("note-whitespace-only", it(114, .note, note: "   \n\t  ")),
        ("note-multiline-collapsed", it(115, .note, note: "First line.\n\nSecond   line.\t Third.")),
        ("note-exactly-280", it(116, .note, note: exact280)),
        ("note-281-cut", it(117, .note, note: exact281)),
        ("note-400-cut-at-word", it(118, .note, note: long)),
        ("note-one-400-char-word", it(119, .note, note: longWord)),
        ("note-cut-leaves-trailing-space-trimmed", it(120, .note, note: String(repeating: "ab ", count: 100))),
        ("note-emoji-300", it(121, .note, note: emoji)),
        ("note-family-emoji-300", it(122, .note, note: family)),
        ("note-combining-300", it(123, .note, note: combining)),
        ("note-flags-300", it(124, .note, note: flags)),
        ("note-cjk-400", it(125, .note, note: cjk)),
        ("note-nbsp-and-unicode-spaces", it(126, .note, note: "a\u{00A0}b\u{2003}c\u{3000}d\u{200B}e")),
        ("frame-full", it(130, .frame, note: "Why this layout", props: Props(link: "https://www.figma.com/design/AbCdEf1234567/Mock-up?node-id=1-3", file: "Mock up"), image: "images/130.png")),
        ("frame-no-note", it(131, .frame, props: Props(link: "https://www.figma.com/design/AbCdEf1234567/Mock-up?node-id=1-3", file: "Mock up"), image: "images/131.png")),
        ("frame-no-file-no-link", it(132, .frame)),
        ("frame-no-image", it(133, .frame, note: "n", props: Props(link: "L", file: "F"))),
        ("frame-long-file-name", it(134, .frame, props: Props(file: String(repeating: "Name ", count: 30)))),
        ("text-full", it(140, .text, note: "Matches our tone", props: Props(site: "example.com", quote: "A quote"))),
        ("text-no-site", it(141, .text, props: Props(quote: "A quote"))),
        ("text-no-quote", it(142, .text, note: "n", props: Props(site: "example.com"))),
        ("text-quote-exactly-140", it(143, .text, props: Props(site: "s", quote: exact140))),
        ("text-quote-141-cut", it(144, .text, props: Props(site: "s", quote: exact141))),
        ("text-quote-with-quotes-and-newlines", it(145, .text, props: Props(site: "s", quote: "He said \"stop\"\nthen left."))),
        ("text-has-no-image-line", it(146, .text, props: Props(site: "s", quote: "q"), image: "images/146.png")),
        ("build-full", it(150, .build, note: "Shipped the fix", props: Props(repo: "annote", branch: "main", files: ["a.swift", "b.swift"]))),
        ("build-no-repo-no-branch", it(151, .build)),
        ("build-branch-only", it(152, .build, props: Props(branch: "feature/x"))),
        ("build-repo-only", it(153, .build, props: Props(repo: "annote"))),
        ("build-4-files", it(154, .build, props: Props(repo: "r", files: ["1", "2", "3", "4"]))),
        ("build-5-files-and-1-more", it(155, .build, props: Props(repo: "r", files: ["1", "2", "3", "4", "5"]))),
        ("build-12-files", it(156, .build, props: Props(repo: "r", files: (1...12).map { "f\($0).swift" }))),
        ("build-empty-files", it(157, .build, props: Props(repo: "r", files: []))),
        ("build-long-file-names-cut-at-40", it(158, .build, props: Props(repo: "r", files: [String(repeating: "f", count: 80) + ".swift"]))),
        ("image-screenshot-full", it(160, .image, note: "Header too tall", props: Props(app: "Safari", window: "Docs - Home", size: "1,586 x 1,026"), image: "images/160.png")),
        ("image-no-app", it(161, .image, props: Props(size: "10 x 10"), image: "images/161.png")),
        ("image-empty-window-skipped", it(162, .image, props: Props(app: "Safari", window: ""), image: "images/162.png")),
        ("image-no-size", it(163, .image, props: Props(app: "Safari", window: "W"), image: "images/163.png")),
        ("image-no-image-path", it(164, .image, props: Props(app: "Safari"))),
        ("image-dropped", it(165, .image, note: "From the client", props: Props(dropped: "Mock up v2.png"), image: "images/165.png")),
        ("image-dropped-wins-over-app", it(166, .image, props: Props(app: "Safari", dropped: "a.png"), image: "images/166.png")),
        ("image-dropped-long-name", it(167, .image, props: Props(dropped: String(repeating: "n", count: 100) + ".png"), image: "images/167.png")),
        ("image-project-with-dash", it(168, .image, props: Props(app: "A"), image: "images/168.png", project: "my-project-2")),
        ("image-quote-in-window", it(169, .image, props: Props(app: "A", window: "He said \"hi\""), image: "images/169.png")),
        ("image-large-id", it(1234567, .image, props: Props(app: "A"), image: "images/1234567.png")),
        // Worst cases: every field at its cap.
        ("worst-frame", it(199, .frame, note: String(repeating: "n", count: 400), props: Props(link: "https://www.figma.com/design/AbCdEf1234567890/" + String(repeating: "s", count: 200) + "?node-id=123-456", file: String(repeating: "f", count: 100)), image: "images/199.png")),
        ("worst-build", it(198, .build, note: String(repeating: "n", count: 400), props: Props(repo: String(repeating: "r", count: 100), branch: String(repeating: "b", count: 100), files: (1...9).map { _ in String(repeating: "f", count: 100) }))),
        ("worst-image", it(197, .image, note: String(repeating: "n", count: 400), props: Props(app: String(repeating: "a", count: 100), window: String(repeating: "w", count: 100), size: "12,345 x 12,345"), image: "images/197.png")),
        ("worst-text", it(196, .text, note: String(repeating: "n", count: 400), props: Props(site: String(repeating: "s", count: 100), quote: String(repeating: "q", count: 400)))),
    ]
    var out: [[String: Any]] = []
    for (name, item) in cases {
        let text = Comment.make(item, vault: URL(fileURLWithPath: vault))
        out.append(FX.kase(name, ["item": FX.item(item), "vault": vault],
                           ["comment": text, "imageNote": orNull(Comment.imageNote(item)), "length": text.count]))
    }
    w.json("comment/make.json", ["note": "Copy comment per case. `vault` is the Annote folder as a POSIX path. Lengths are in Swift Characters (grapheme clusters), not bytes or scalars: the Rust port must count the same. The Rust port must join the image path with '/', whatever the OS.",
                                 "caps": ["note": Comment.noteMax, "quote": Comment.quoteMax, "field": Comment.fieldMax, "file": Comment.fileMax, "files": Comment.filesMax, "worstCase": Comment.worstCaseMax,
                                          "frameLine": Comment.frameLine], "cases": out])

    // oneLine on its own, the cut every field goes through.
    let oneLines: [(String, String, Int)] = [
        ("empty", "", 10), ("short", "hello", 10), ("exactly-n", "0123456789", 10), ("one-over", "01234567890", 10), ("spaces-collapse", "a  b\t\nc", 10),
        ("cut-trims-space-before-dots", "abcdef gh ijk lmn", 10), ("cut-in-a-word", "abcdefghijklmnop", 10), ("only-spaces", "   ", 10), ("n-is-3", "abcdef", 3),
        ("n-is-4", "abcdef", 4), ("emoji", String(repeating: "\u{1F600}", count: 20), 10), ("family", String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", count: 20), 10),
        ("combining", String(repeating: "e\u{0301}", count: 20), 10), ("crlf", "a\r\nb", 10), ("cut-point-lands-on-space", "abcdefg hij klm", 10),
        ("unicode-whitespace", "a\u{00A0}\u{00A0}b\u{2028}c", 10),
    ]
    w.json("comment/oneline.json", ["cases": oneLines.map { FX.kase($0.0, ["text": $0.1, "n": $0.2], Comment.oneLine($0.1, $0.2)) }])
}

// MARK: Summary and week ids

func fixtureSummary(_ w: FixtureWriter) {
    let base = FX.at(2026, 12, 14, 9)
    func it(_ id: Int, _ kind: Kind, _ note: String, link: String? = nil) -> Item {
        Item(id: id, kind: kind, title: "T", created: base, note: note, props: Props(link: link), project: "harbor")
    }
    let sets: [(String, [Item])] = [
        ("empty", []),
        ("one-decided", [it(101, .note, "Cut the tour.")]),
        ("shipped-and-decided", [it(105, .build, "Shipped the fix"), it(101, .note, "Cut the tour"), it(103, .image, "Header too tall")]),
        ("only-no-note", [it(110, .image, ""), it(111, .frame, "  "), it(112, .text, "")]),
        ("all-three-sections", [it(120, .build, "B1"), it(121, .frame, "F1", link: "https://www.figma.com/design/AbCdEf1234567/M?node-id=1-3"), it(122, .note, ""), it(123, .text, "T1"), it(124, .image, "")]),
        ("sorted-by-number-not-input-order", [it(130, .note, "c"), it(128, .note, "a"), it(129, .note, "b")]),
        ("long-note-cut-280", [it(140, .note, String(repeating: "word ", count: 80))]),
        ("multiline-note-collapsed", [it(141, .note, "a\n\nb")]),
        ("build-without-note-goes-to-no-note", [it(150, .build, "")]),
        ("link-only-on-props", [it(151, .frame, "Layout", link: "https://x.test/a")]),
    ]
    var out: [[String: Any]] = []
    for (name, items) in sets {
        let d = Digest(items)
        out.append(FX.kase(name, ["items": items.map(FX.item), "week": ["year": 2026, "week": 51], "project": "Harbor"],
                           ["markdown": d.markdown(week: WeekID(year: 2026, week: 51), project: "Harbor"), "isEmpty": d.isEmpty,
                            "shipped": d.shipped.map(\.id), "decided": d.decided.map(\.id), "noNote": d.noNote.map(\.id), "cite": Digest.cite(d.noNote)]))
        w.text("summary/\(name).md", d.markdown(week: WeekID(year: 2026, week: 51), project: "Harbor"))
    }
    w.json("summary/digest.json", ["note": "Weekly Summary. Sections: Shipped (Build with a note), Decided (anything else with a note), No note. Items sorted by number.", "cases": out])

    // WeekID: ISO 8601 weeks, read in the zone the fixtures run in (UTC).
    let dates: [(String, Date)] = [
        ("2026-12-14 Monday", FX.at(2026, 12, 14)), ("2026-12-20 Sunday", FX.at(2026, 12, 20, 23, 59, 59)), ("2026-12-21 Monday", FX.at(2026, 12, 21, 0, 0, 0)),
        ("2026-12-28 Monday, week 53", FX.at(2026, 12, 28)), ("2027-01-01 Friday, still week 53 of 2026", FX.at(2027, 1, 1)),
        ("2027-01-03 Sunday, still week 53 of 2026", FX.at(2027, 1, 3, 23, 59, 59)), ("2027-01-04 Monday, week 1", FX.at(2027, 1, 4, 0, 0, 0)),
        ("2024-12-30 Monday, week 1 of 2025", FX.at(2024, 12, 30)), ("2025-01-01 Wednesday, week 1", FX.at(2025, 1, 1)), ("2021-01-03 Sunday, week 53 of 2020", FX.at(2021, 1, 3)),
        ("2020-02-29 leap day", FX.at(2020, 2, 29)), ("2026-01-01 Thursday, week 1", FX.at(2026, 1, 1)), ("2023-01-01 Sunday, week 52 of 2022", FX.at(2023, 1, 1)),
    ]
    var weeks: [[String: Any]] = []
    for (name, d) in dates {
        let id = WeekID(d)
        weeks.append(FX.kase(name, ["date": FX.iso(d)], ["year": id.year, "week": id.week, "label": id.label, "file": id.file]))
    }
    w.json("summary/week-id.json", ["note": "Which ISO week a date is in, read in UTC. `file` is the name of the summary file, year-Www.", "cases": weeks])

    var shifts: [[String: Any]] = []
    for (name, y, wk, n) in [("back one", 2026, 51, -1), ("forward one", 2026, 51, 1), ("forward into week 53", 2026, 52, 1), ("week 53 forward into next year", 2026, 53, 1),
                             ("week 1 back into last year", 2027, 1, -1), ("across a whole year", 2026, 10, 52), ("zero", 2026, 10, 0), ("back across year start", 2026, 2, -5), ("forward many", 2026, 40, 30)] {
        let s = WeekID(year: y, week: wk).shifted(n)
        shifts.append(FX.kase(name, ["year": y, "week": wk, "by": n], ["year": s.year, "week": s.week, "label": s.label, "file": s.file]))
    }
    w.json("summary/week-shift.json", ["cases": shifts])
}

// MARK: Figma links

func fixtureFigmaLink(_ w: FixtureWriter) {
    let key = "AbCdEf1234567890"
    let inputs: [(String, String)] = [
        ("design-link", "https://www.figma.com/design/\(key)/Mock-up?node-id=1-3"),
        ("design-link-colon-node", "https://www.figma.com/design/\(key)/Mock-up?node-id=1:3"),
        ("file-link-rewritten-as-design", "https://www.figma.com/file/\(key)/Mock-up?node-id=1-3"),
        ("proto-link", "https://www.figma.com/proto/\(key)/Flow?node-id=10-20"),
        ("bare-host", "https://figma.com/design/\(key)/Mock-up?node-id=1-3"),
        ("uppercase-host", "https://WWW.FIGMA.COM/design/\(key)/Mock-up?node-id=1-3"),
        ("no-slug", "https://www.figma.com/design/\(key)?node-id=1-3"),
        ("no-slug-trailing-slash", "https://www.figma.com/design/\(key)/?node-id=1-3"),
        ("slug-with-percent", "https://www.figma.com/design/\(key)/Mock%20up%20v2?node-id=1-3"),
        ("slug-with-dashes-become-spaces", "https://www.figma.com/design/\(key)/My-Cool-File?node-id=1-3"),
        ("slug-with-utf8-percent", "https://www.figma.com/design/\(key)/Caf%C3%A9-menu?node-id=1-3"),
        ("branch-link", "https://www.figma.com/design/\(key)/branch/BrNcH12345678/Mock-up?node-id=1-3"),
        ("extra-query-params-dropped", "https://www.figma.com/design/\(key)/Mock-up?node-id=1-3&t=abc&p=f&m=dev"),
        ("node-id-not-first-param", "https://www.figma.com/design/\(key)/Mock-up?t=abc&node-id=12-34"),
        ("fragment-ignored", "https://www.figma.com/design/\(key)/Mock-up?node-id=1-3#top"),
        ("surrounding-whitespace-trimmed", "  \n https://www.figma.com/design/\(key)/Mock-up?node-id=1-3 \n"),
        ("big-node-ids", "https://www.figma.com/design/\(key)/M?node-id=123456-789012"),
        ("no-node-id", "https://www.figma.com/design/\(key)/Mock-up"),
        ("empty-node-id", "https://www.figma.com/design/\(key)/Mock-up?node-id="),
        ("bad-node-id-letters", "https://www.figma.com/design/\(key)/Mock-up?node-id=a-b"),
        ("bad-node-id-three-parts", "https://www.figma.com/design/\(key)/Mock-up?node-id=1-2-3"),
        ("bad-node-id-semicolon", "https://www.figma.com/design/\(key)/Mock-up?node-id=1;2"),
        ("http-refused", "http://www.figma.com/design/\(key)/Mock-up?node-id=1-3"),
        ("other-host-refused", "https://evil.example/design/\(key)/Mock-up?node-id=1-3"),
        ("lookalike-host-refused", "https://www.figma.com.evil.example/design/\(key)/Mock-up?node-id=1-3"),
        ("subdomain-refused", "https://staging.figma.com/design/\(key)/Mock-up?node-id=1-3"),
        ("userinfo-host-trick-refused", "https://www.figma.com@evil.example/design/\(key)/Mock-up?node-id=1-3"),
        ("figjam-refused", "https://www.figma.com/board/\(key)/Board?node-id=1-3"),
        ("make-refused", "https://www.figma.com/make/\(key)/Thing?node-id=1-3"),
        ("community-refused", "https://www.figma.com/community/file/123"),
        ("key-too-short", "https://www.figma.com/design/short/Mock-up?node-id=1-3"),
        ("key-with-dash", "https://www.figma.com/design/Ab-CdEf1234567/Mock-up?node-id=1-3"),
        ("key-40-chars", "https://www.figma.com/design/\(String(repeating: "a", count: 40))/M?node-id=1-3"),
        ("key-41-chars-refused", "https://www.figma.com/design/\(String(repeating: "a", count: 41))/M?node-id=1-3"),
        ("key-10-chars", "https://www.figma.com/design/\(String(repeating: "a", count: 10))/M?node-id=1-3"),
        ("key-9-chars-refused", "https://www.figma.com/design/\(String(repeating: "a", count: 9))/M?node-id=1-3"),
        ("path-only-design", "https://www.figma.com/design?node-id=1-3"),
        ("empty-string", ""),
        ("whitespace-only", "   "),
        ("two-lines-refused", "https://www.figma.com/design/\(key)/Mock-up?node-id=1-3\nhttps://www.figma.com/design/\(key)/Other?node-id=2-3"),
        ("space-inside-refused", "https://www.figma.com/design/\(key)/Mock up?node-id=1-3"),
        ("plain-text-refused", "Mock up frame"),
        ("too-long-refused", "https://www.figma.com/design/\(key)/" + String(repeating: "a", count: 2100) + "?node-id=1-3"),
        ("long-but-under-2048", "https://www.figma.com/design/\(key)/" + String(repeating: "a", count: 1900) + "?node-id=1-3"),
        ("explicit-port", "https://www.figma.com:443/design/\(key)/Mock-up?node-id=1-3"),
        ("double-slash-in-path", "https://www.figma.com/design//\(key)/Mock-up?node-id=1-3"),
        ("trailing-extra-path-segment", "https://www.figma.com/design/\(key)/Mock-up/extra?node-id=1-3"),
        ("slug-is-only-dashes", "https://www.figma.com/design/\(key)/---?node-id=1-3"),
        ("slug-with-plus", "https://www.figma.com/design/\(key)/a+b?node-id=1-3"),
        ("javascript-scheme-refused", "javascript:alert(1)"),
        ("ftp-refused", "ftp://www.figma.com/design/\(key)/M?node-id=1-3"),
        ("branch-without-name", "https://www.figma.com/design/\(key)/branch/BrNcH12345678?node-id=1-3"),
        ("branch-key-too-short", "https://www.figma.com/design/\(key)/branch/x/Mock-up?node-id=1-3"),
    ]
    var out: [[String: Any]] = []
    for (name, raw) in inputs {
        let p = FigmaLink.parse(raw)
        let exp: Any = p.map { ["fileKey": $0.fileKey, "fileName": $0.fileName, "nodeID": $0.nodeID, "url": $0.url] as [String: Any] } ?? NSNull()
        out.append(FX.kase(name, ["text": raw], exp))
    }
    w.json("figma-link/parse.json", ["note": "Clipboard text in, link out (null when it is not a single Figma frame link). The host check is exact: figma.com or www.figma.com, https only. Percent-decoding and URL parsing here follow Foundation's URLComponents: check the odd cases against the `url` crate in the port.", "cases": out])
}
