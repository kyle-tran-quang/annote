# Library window: ownership and contract (sub-task 8)

The Library is the second window. It has its own state machine inside `AppModel`, on its own channel, so the island's `UiState` is
never touched. The page holds **no rules**: it draws `LibState` and sends `LibCommand`s. Rust decides everything. Ported from
`Sources/AnnoteApp/Library/*.swift` (reference only: do not edit anything under `Sources/`).

```
page (React)  --library_command(json)-->  Msg::Library  -->  AppModel::library_command_json  -->  LibState JSON
page          <--app://library event----  controller loop publishes LibState after every message, only while open
```

## The shape

- `mod.rs` (lead): `Frame` (open, page, mode, project, selected item, query, sidebar), `LibCommand` (`{ "area": .., "op": .. }`),
  `LibState`, `LibItem`, `LibProject`, base64 helpers, `lib_notice(text)`. Do not edit it. Ask for what you need.
- One file per area, each with the same six names: `State` (what it remembers), `View` (what the page draws, `Serialize`),
  `Cmd` (what the page sends, `Deserialize`), `<area>_cmd`, `<area>_nav`, `fill_<area>`. Keep the names: `mod.rs` calls them.
- `Nav` says what the frame moved (`Project`, `Page`, `Mode`, `Item`, `Query`, `Closed`). Reset what belongs to the place left.
- `self.library.frame` is readable by everyone and written only by `mod.rs`. Other areas' `State` is readable (`pub(crate)`
  fields) and written only by their owner. To make another area do something, report it: do not reach in.
- To show an item (after an Add or a paste) call `self.library_select(id, focus_note)`. It is the only way an area moves the frame.
- Cross-area contracts: the item page's Edit button sends `{ area: "editor", op: "open", id }` and the editor leaves with `{ area:
  "editor", op: "close" }` (already in `editor.rs`). `ProjectSettingsPage` (projects) mounts `HandoffSection` (handoff). The frame
  mounts `AddMenu`, `UndoBar` and `ZoomControl` (the Toolbar mounts that one while the mode is timeline and a project is in view).
- Items and projects are the model's own: `self.items`, `self.projects`, `self.item(id)`, `self.refresh()`, `self.sv.vault` (the
  core `Vault` has every write you need: add, set_note, set_title, set_starred, move_item, set_edited, create/rename/delete project,
  set_about, set_cover, set_timeline_heading). `self.delete(id)` and `self.undo_delete()` (card.rs) are the one delete and Undo for
  items. They are a stack: an Undo restores the newest.
- `self.sv.files` (`services::Files`): `downloads_dir()`, `reveal(path)`, `open_with(app, folder)`. `self.sv.clipboard`, `self.sv.store`
  (preferences), `self.now()` (seconds), `self.sv.vault.root()`. A `Rig` in `fakes.rs` gives a test a temp vault and fakes for all of them.
- Failures: `self.lib_notice(words::library::...)`. Never invent a string. Every fixed string is in `core/src/words.rs`
  (`words::library` has about 230), and reaches the page through `windows/ui/src/words.ts`: `w("name")`, `t("lib.template", a, b)`,
  `itemCount(n)`. If one is missing, report it (the lead adds it and regenerates `words.json`).
- Binary data (a picture to import, a rendered preview) crosses as base64 in the JSON: `b64_encode`, `b64_decode`, `png_data_url`.
- A page-side picture URL is `fileSrc(path)` from `appBridge.ts` (asset protocol, `$HOME/Annote/**` only).

## Agents and files

Each agent writes only its own files. A need from another file is a line in your report, not an edit.

| Agent | Rust | UI (`windows/ui/src/library/`) | Swift reference (`Sources/AnnoteApp/Library/`) |
|---|---|---|---|
| frame | none (the frame's rules are in `mod.rs`, lead) | `LibraryApp.tsx`, `frame/*` | `LibraryView`, `LibraryToolbar`, `LibraryState` (frame parts) |
| projects | `projects.rs` | `projects/*` | `LibrarySidebar`, `LibraryProjectGrid`, `LibraryProjectSettings`, `LibraryAddButton`, `LibraryDrop` |
| timeline | `timeline.rs`, `core/src/grouping.rs`, `Sources/AnnoteChecks/FixtureGrouping.swift` | `timeline/*` | `LibraryTimeline`, `LibraryGrouping`, `ItemSelection` (core) |
| item | `item.rs` | `item/*` (also `UndoBar.tsx`: the delete Undo bar, mounted by the frame on every page) | `LibraryItemPage`, `LibraryItemDetail` |
| themes | `themes.rs` | `themes/*` | `LibraryThemesView`, `ThemeCanvasModel` |
| arrange | `arrange.rs` | `arrange/*` | `LibraryArrangeView` |
| handoff | `handoff.rs`, `core/src/handoff.rs`, `Sources/AnnoteChecks/FixtureHandoff.swift` | `handoff/*` | `HandoffController`, `HandoffBuilder`, `HandoffTargets` |
| editor | `editor.rs` | `editor/*` | `PictureEditorState`, `PictureEditorView`, `PictureRenderer` |

Lead-owned, do not edit: `mod.rs` here, `../model.rs`, `../api.rs`, `../types.rs`, `../services.rs`, `../fakes.rs`,
`win/shell.rs`, `lib.rs`, `windows/ui/src/library/{libTypes,libBridge,useLibState,props}.ts`, `tokens.css`,
`windows/ui/src/{words.ts,words.json,appBridge.ts,appTypes.ts,main.tsx}`, `core/src/words.rs`.

## New core modules and fixtures (timeline, handoff)

`core/src/grouping.rs` (timeline) and `core/src/handoff.rs` (handoff) are registered in `core/src/lib.rs`, and
`fixtureGrouping(w)` and `fixtureHandoff(w)` are called from `FixtureWriter.generateFixtures`. Each is a stub: fill it in, and do not
edit `lib.rs` or `FixtureWriter.swift`. Method: write the Swift fixture first (real `LibraryGrouping` / `HandoffBuilder` over fixed
inputs, nothing read from the machine), run `scripts/fixtures.sh` (needs Swift, UTC), then port to Rust and test against
`core/fixtures/<name>/*.json` with `testkit`. Follow `core/fixtures/README.md`. Never edit a fixture to make Rust pass. Add the new
folder's row to `core/fixtures/README.md` (that file is theirs to extend, in their own row only).
Two agents run `scripts/fixtures.sh`: it rewrites the whole `core/fixtures/` tree from Swift, so it is deterministic and a second run
by the other agent gives the same bytes for the other's files once both Swift fixtures exist. Run `scripts/fixtures.sh --check` to
see that only your own folder differs.

## UI rules

- A component takes `LibProps` (`state`, `send`) and nothing else it did not get from them. Look an item up with `itemById(state, id)`.
- Colours, radii and spacing come from `tokens.css` variables (`--lib-*`). Add no colour of your own. Each area has its own css file
  in its folder, named `<area>.css`, with class names starting `lib-<area>-`.
- Every control is a real `<button>` / `<input>` with an accessible name from `w(..)`. Keyboard works. Focus is visible. Reduced
  motion is honoured (tokens.css turns transitions off).
- No em dashes, middots as separators, decorative symbols (check mark, cross, bullets, plus, triangles), exclamation marks, emoji.
  Draw chevrons and plus signs with CSS. Say "save", not "capture".
- `data-testid` on what a test must find: `lib-<area>-<thing>`.
- Types in `<area>/types.ts` mirror the Rust `View` and `Cmd` field for field (camelCase). `libTypes.ts` joins them: it needs no edit.
  The `Cmd` in TS is the Rust `Cmd` WITHOUT the `area` tag: `{ op: "setZoom"; stop: number }`.

## Checks (what "done" means for an area)

- Rust: `cd windows/src-tauri && cargo test --offline --lib <area>` and `cargo clippy --offline --all-targets -- -D warnings`.
  Tests drive the model like the page does: `r.model.library_command_json(r#"{"area":"..","op":".."}"#)` on a `Rig`. Test what a
  person sees (state after the command), not private helpers. At least one test per command, and one per refusal or edge.
- UI: `cd windows/ui && npx tsc --noEmit && npm run build`. The UI-tests agent writes the browser checks last. Make each
  component work from a state set with `window.__annoteLib.setState(..)` so it can be tested without Rust.
- Say "type-checked" or "checked on the Mac", never "works on Windows".

## What is not in scope

Ask (the model chat), Settings page content (sub-task 9), the first-run window (sub-task 10), updates and packaging (11),
dictation, moving the save folder.
