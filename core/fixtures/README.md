# Parity fixtures

Golden files from the Swift code. The Swift code in `Sources/AnnoteCore/` is the reference. The Rust core (`core/src/`, sub-task 3) must give the same answers for the same inputs.

Nothing here is written by hand except this file. Do not edit a fixture to make a Rust test pass. If Swift is wrong, fix Swift, then regenerate.

## Regenerate

```
scripts/fixtures.sh            writes core/fixtures/
scripts/fixtures.sh --check    writes to a temp folder and fails if it differs from the committed files
```

Needs a Mac with Swift. The generator is `Sources/AnnoteChecks/Fixture*.swift`, run as `AnnoteChecks --fixtures <folder>`. It runs real `AnnoteCore` code over fixed inputs. It reads no clock, network, user vault or user defaults, and it refuses to run outside UTC (the script sets `TZ=UTC`). Two runs give the same bytes. `scripts/check.sh` does not run it.

## Format

Each `*.json` file is `{ "note": "...", "cases": [ { "name", "input", "expected" } ] }`. Keys are sorted. Some files add `constants`, which are the numbers the Swift rules use, so a Rust test can assert its own constants match.

- `input` is everything the function needs, written out. A date is an ISO 8601 string in UTC. An item is an object with the item file's fields plus `project`, `fileName`.
- `expected` is what Swift answered. `null` means "nothing": a file that is skipped, a link that is refused, an edit that changed nothing. Each file's `note` says which.
- A few files are not case lists: `vault/scenario.json` (a script of operations), `nudge/ticks.json` and `double-tap/detector.json` (scripts of events), `themes/relations.json` (one input, many questions).
- `item-file/encode/*.md` and `summary/*.md` hold the exact bytes, one file per case, so a test can diff without parsing.

## How to compare

| Kind of value | Rule |
|---|---|
| Strings, integers, booleans, order of lists | Exact. |
| Item file text, Copy comment text, summary markdown, story file text | Byte for byte. |
| Positions, sizes, scales (`canvas/`, `picture/layout`, `picture/zoom`, `geometry/`) | Equal to 1e-9. They come from `sin`, `cos`, `pow`, `log` and `exp`. |
| Colours (`picture/`) | Equal to 1e-12. |
| 64-bit integers (`canvas/mix.json`) | A string of digits, because JSON numbers lose precision above 2^53. Parse as `u64`. Integer arithmetic wraps. |
| Lengths | Swift `Character` count, which is a grapheme cluster, not a byte or a scalar. `comment/make.json` has emoji, ZWJ family and combining cases for this. Use the `unicode-segmentation` crate, or report that it cannot be matched. |

## Folders

| Folder | What it holds | Port to |
|---|---|---|
| `item-file/` | Item file encode, decode (47 cases of skipped and tolerated files), round trip, version rule | `ItemFile` |
| `comment/` | Copy comment for every kind and every cap, and the one-line cut | `Comment` |
| `summary/` | Weekly summary markdown, ISO week ids and shifting | `Summary` |
| `figma-link/` | Clipboard text to a Figma frame link, 53 cases including what is refused | `FigmaLink` |
| `vault/` | Folder names, title cleaning, path rules, and a 55 step scenario that replays on an empty folder | `Vault` |
| `note-rules/` | What a close writes, idle close, corner keyboard rule, timing constants | `NoteRules` |
| `hot-corner/` | macOS corner values to status, pointer to corner, reveal zone | `HotCorner` (shared rules) |
| `double-tap/` | 36 scripts of samples to the taps that fire | `DoubleTap` |
| `hotkey/` | Shortcut validation, stored shortcut JSON, key names | `Hotkey` (shared parts) |
| `update/` | Version parse and compare, latest release JSON to an answer, allowed download hosts | `Update` |
| `nudge/` | Scripts of one-minute ticks and the state after each | `Nudge` |
| `words/` | Every fixed UI string, the banned list, the word budgets | `Words`, and the React UI |
| `themes/` | Grouping, stemming, tokens, template titles, relations | `ThemeGrouper`, `ItemRelations` |
| `canvas/` | Card sizes, the layout, titles, links, zoom and pan | `ThemeCanvasLayout`, `CanvasView` |
| `story/` | Arrange edits, outline, the story file | `Story`, `StoryStore` |
| `picture/` | Colour maths, presets, layout, clamp, zoom, swipe, export name | picture editor numbers |
| `geometry/` | Notch width, window snapping, drag rule, selection rectangle | geometry |

## Not covered, on purpose

- **Image work.** Format conversion (`ImageImport`), the picture renderer, Vision text reading, and screenshots. They need pixels and are tested on each platform (plan, sub-task 6).
- **Anything that talks to the OS.** Windows and displays, hotkey registration, permissions, login item, clipboard, Keychain, the updater's download and code-signature checks. Only their pure rules are here.
- **The Ask pane** (models, plans, sources, chain). Out of scope for the Windows port (plan, "Out of scope").
- **The `Models` and `Library` view state.** They are AppKit and SwiftUI types.

## macOS only, kept for the record

These files exist so the rule is written down. The Windows shell has its own version, so do not port them as they are:
`hotkey/carbon-from-flags.json`, `hotkey/system-shortcuts-parse.json`, `update/replaceable-place.json`, `geometry/quartz.json`, and the `settingsLink` field in `hotkey/validate.json`.

Modifier bits in `hotkey/` are Carbon's (command 0x100, shift 0x200, option 0x800, control 0x1000). Keep the same bits in Rust so a stored shortcut loads on both. Key codes are macOS virtual key codes. The Windows shell maps its own codes to them.

## Unverified

Cases where Swift leans on Foundation and a Rust crate may differ. Run them first and report any difference rather than adjusting the fixture.

- `vault/folder-name.json`: `lowercased()` and `CharacterSet.alphanumerics` on non-ASCII text (for example `İstanbul` gives `i̇stanbul` with a combining dot, and `ß` stays `ß`).
- `themes/tokens.json`, `themes/group.json`: diacritic folding, and splitting of scripts that have no spaces (Japanese).
- `figma-link/parse.json`: `URLComponents` quirks (double slash, explicit port, percent decoding, `+` in a name). Check against the `url` crate.
- `item-file/decode.json`: `ISO8601DateFormatter` (a fractional second is refused, an offset is accepted and converted to UTC), and `JSONSerialization` number handling (`134.0` is read as 134, `134.5` is refused).
- `comment/make.json` and `comment/oneline.json`: grapheme counting.
- `picture/layout.json`: rounding at exactly .5 (Swift rounds half away from zero), and how a NaN or infinite slider is read.
- `canvas/layout.json`: the exact floating point of the spiral. A difference in the last bits can move a card by a tiny amount and change which spot is free. If a spot changes, that is a real bug in the port: the order of placement is part of the answer.

## What a green Rust run proves

That the Rust core gives the same answer as Swift on these inputs. It does not prove the app works on Windows. Windows platform behavior (non-activating window, hotkeys, capture, dictation, backdrop) is still unverified and is tested by hand on a device (plan, sub-task 10).
