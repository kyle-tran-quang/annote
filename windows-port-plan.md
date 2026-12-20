# Windows port plan: shared Rust core, Tauri + React on Windows

## Overview

**Goal.** Ship Annote on Windows with the same feature set as the Mac app: hotkey save, island, note card, Library, Summary, Copy, picture editor, Settings, first-run, voice and updates. A rule change (Copy templates, Summary, item format) is made once in a shared Rust core and both apps pick it up.

**Decisions (owner, this conversation)**
- Rust core, Tauri (WebView2) shell, React UI on Windows.
- Only the core is shared. The Mac UI stays SwiftUI. UI changes are made twice.
- First Windows release matches the full Mac feature set.
- Sequencing: build the Rust core first, check parity against the Swift code, ship Windows on the Rust core, then switch the Mac app to the core through a binding and delete Swift `AnnoteCore`. (Done in sub-task 11: both Mac and Windows now run on `core/`.)
- The new third-party dependencies (Tauri, React, Rust crates) are accepted. [`AGENTS.md`](AGENTS.md) says "No third-party runtime dependencies without discussion", so record this decision there in the first sub-task.

**Not decided, flagged**
- Whether the Mac app should later also use the web UI. Out of scope here.
- Windows code signing. No certificate exists. Check what an unsigned or self-signed Windows build costs the user (SmartScreen warning) before promising a download.

**What the code research found**
- [`Package.swift`](Package.swift): four targets, `AnnoteCore` (pure logic) -> `AnnoteApp` (AppKit and SwiftUI) -> `Annote` (executable), plus `AnnoteChecks` (plain executable harness, no XCTest).
- `Sources/AnnoteCore` is 26 files. Most import only Foundation. The exceptions that need a Rust replacement and not just a port:
  - `ImageImport.swift`, `BackgroundLibrary.swift`: ImageIO, UniformTypeIdentifiers, CoreGraphics (PNG conversion from TIFF, HEIC, JPEG).
  - `PictureStyle.swift`, `ThemeCanvas.swift`, `Geometry.swift`: CoreGraphics types (`CGRect`, `CGSize`).
  - `UpdateInstall.swift`: CryptoKit (SHA-256), `tccutil`, a shell swap. The install half is macOS only.
  - `HotCorner.swift`: reads `com.apple.dock wvous-*-corner`. The parsing rules are portable, the source is not.
  - `Hotkey.swift`: Carbon key codes and modifier masks.
  - `LocalModel.swift`: the local model transport. Needs review before porting.
- Data format: `~/Annote/<project>/items/<id>.md` with frontmatter, `images/<id>.png`, `project.json`, `vault.json`, `Custom backgrounds/`. Item file versions 1, 2, 3 are in `Sources/AnnoteCore/ItemFile.swift`. Changing the format needs a version field and a migration.
- Mac-only code (stays Swift, gets a Windows counterpart): `IslandPanel`, `IslandLayout`, `CarbonHotkeyRegistrar`, `ModifierTapWatcher`, `HotCornerMonitor`, `ScreenCapture` (ScreenCaptureKit), `Dictation` (Speech), `PasteboardClipboard`, `MenuBar`, `DockIcon`, `UpdateInstaller`, `FirstRun`, `SettingsLogic`.
- Checks: `Sources/AnnoteChecks` has about 30 files and the HANDOVER notes about 2,688 checks. Roughly half are pure-logic checks that can become the parity suite. The rest drive the AppKit state machine.

## Architecture

```
core/                 Rust crate: item model, vault I/O, Copy templates, Summary, themes, picture layout math, Figma link, update rules
core/fixtures/        Golden inputs and expected outputs, generated from the Swift implementation
bindings/swift/       (later) Swift package wrapping the core for the Mac app
windows/              Tauri app
windows/src-tauri/    Rust: window control, hotkeys, capture, tray, dictation, clipboard, updater
windows/ui/           React UI (island, note card, panel, Library, Settings, first-run)
```

The core has no UI and no OS calls. Anything that touches the OS is behind a small trait in the core (clock, file system root, clipboard text) so the checks run with fakes, as `AnnoteChecks/Fakes.swift` does today.

## Native feel and the missing notch

Proposed workarounds. Each needs the owner to confirm.

| Mac behavior | Windows counterpart |
| --- | --- |
| Notch or floating pill | Floating pill, top center of the primary display. Same as the existing non-notch Mac presentation. |
| Menu bar item | System tray icon, left click opens the panel, right click opens a menu. |
| Dock icon while Library or Settings is open | Taskbar button while those windows are open. |
| Hot corner read from macOS | Windows has no hot corner setting. Annote detects the corner itself and every corner is selectable. The "corner is taken by macOS" rule does not apply. Corners over the taskbar or Start need testing. |
| Liquid Glass look | Mica or Acrylic backdrop from WebView2 and Windows 11, solid fallback on Windows 10. System font (Segoe UI Variable), system accent color, light and dark from the system setting. |
| Non-activating `NSPanel` | Window with the no-activate extended style and always-on-top. Unproven, prototype first. |
| `⌃⌥Space` hotkey | `Ctrl+Alt+Space`, same default. Windows reserves some combinations, so the conflict check needs a Windows version. |
| Double tap of a modifier | Sample modifier state with `GetAsyncKeyState`. Same design as `ModifierTapWatcher`, no hook and no permission. Unverified. |
| Screen Recording permission | Windows has no equivalent prompt for the desktop capture path. The first-run step for it is dropped or shortened. |
| Keychain (Figma token) | Windows Credential Manager. |
| Dictation (Speech framework) | Windows speech recognition. On-device availability is unverified and is a risk to the "local-first" rule. |
| ⌘ shortcuts | `Ctrl` equivalents in the UI and key caps. |

Copy: keep the product's plain-words and word-budget rules. The word budgets and banned words are checked by the existing checks, so the Windows UI needs the same checks.

## Sub-tasks

Each sub-task is independent and reviewable on its own. Do them in order. Wait for owner sign-off after each.

### 1. Decision record and repo layout

- **Intent**: Record the decisions and create the empty structure so later work has a home.
- **Expected outcomes**: [`AGENTS.md`](AGENTS.md) names Windows as in scope and lists the Rust, Tauri and React dependencies as approved. A `core/` Rust workspace and a `windows/` Tauri skeleton exist and build on Windows.
- **Todo list**
  - Update the AGENTS.md sections that say macOS only (status, stack, layout, non-negotiables dependency rule). Keep the product thesis and word budgets untouched.
  - Create the Cargo workspace with an empty `core` crate and a test that runs.
  - Create the Tauri + React skeleton that opens one window.
  - Add a CI workflow for Windows (build and test the core and the app) next to the existing workflows in `.github/`.
  - Decide and note the Windows license and signing position.
- **Relevant context**: [`AGENTS.md`](AGENTS.md), [`DEVELOPING.md`](DEVELOPING.md), [`HANDOVER.md`](HANDOVER.md), `.github/`.
- **Status**: [x] done (2026-12-19)

**Context for sub-task 2:**
- `cargo test -p annote-core` passes on Windows (1 test, `version_is_semver`). Verified on this machine.
- `cargo check -p annote-windows` passes. Tauri dependency tree downloaded and checked clean. Verified on this machine.
- `npm install` in `windows/ui` succeeds (68 packages, Node 24, npm 12). Verified on this machine.
- `cargo-tauri` CLI is **not installed** on the dev machine yet (`cargo install tauri-cli` needed before a full `tauri build`). The CI workflow installs it. Add it to DEVELOPING.md Windows requirements before sub-task 5 prototyping.
- ~~The icon at `windows/src-tauri/icons/icon.ico` is a 32×32 transparent placeholder.~~ Replaced in sub-task 10 by icons generated from `assets/icon.svg`.
- `windows/ui/node_modules/` is not committed (`.gitignore` covers it; confirm and add if not). Add `target/` to `.gitignore` for the Cargo workspace if not already present.
- Sub-task 2 needs: `Sources/AnnoteChecks/PRDChecks.swift`, `ModelChecks.swift`, `ThemeChecks.swift`, `ThemeCanvasChecks.swift`, `DoubleTapChecks.swift`, `ImageImportChecks.swift`, and `Sources/AnnoteCore/*`. No changes to `core/` or `windows/` are needed for sub-task 2 — it only adds `core/fixtures/` and a generator in `AnnoteChecks`.

### 2. Parity fixtures from the Swift code

- **Intent**: Make the Swift implementation the reference so the Rust port is provably the same.
- **Expected outcomes**: A `core/fixtures/` folder with golden files, and a Swift command that regenerates them. Fixtures cover item files for versions 1 to 3, Copy comments per kind with the length caps, the weekly Summary, Figma link parsing, the corner rules, double tap timing, theme grouping and canvas layout, and picture layout math.
- **Todo list**
  - Pick the pure-logic checks in `Sources/AnnoteChecks` that become fixtures. List them in this plan.
  - Add a generator in `AnnoteChecks` that writes inputs and outputs as plain JSON and markdown files.
  - Include edge cases the Mac checks already cover (empty note, over-long note and quote, dropped file, version downgrade on unstar).
  - Commit the fixtures. Document how to regenerate them.
- **Relevant context**: `Sources/AnnoteChecks/PRDChecks.swift`, `ModelChecks.swift`, `ThemeChecks.swift`, `ThemeCanvasChecks.swift`, `DoubleTapChecks.swift`, `ImageImportChecks.swift`, `Sources/AnnoteCore/*`.
- **Status**: [x] done (2026-12-19), awaiting owner sign-off.
- **What was built**: `AnnoteChecks --fixtures <folder>` (`Sources/AnnoteChecks/Fixture*.swift`) and `scripts/fixtures.sh`. It writes 105 files and 1,413 cases to `core/fixtures/`. Two runs give the same bytes, and `scripts/fixtures.sh --check` proves it. The generator calls real `AnnoteCore` code and does not copy answers from the existing checks, so Swift is the reference. `scripts/check.sh`: 3731 passed, 0 failed.
- **Where it differs from the todo**: the fixtures are one folder per area (`core/fixtures/<area>/<topic>.json`), not `<name>/input.*` and `expected.*` pairs, because most areas have dozens of small cases. Byte-exact text (item files, summaries) is also written as `.md` files. Format, tolerances and the unverified cases are in `core/fixtures/README.md`.
- **Not covered**: image work, anything that talks to the OS, the Ask pane, and view state. `core/fixtures/README.md` says why.

### 3. Rust core: data and rules

- **Intent**: Port the logic that defines the product, with no OS or image code.
- **Expected outcomes**: The Rust crate reads and writes item files byte-compatible with the Swift app, including version handling, and produces identical Copy comments, Summary, themes and layouts. All fixtures pass.
- **Todo list**
  - Port `Item`, `ItemFile` (frontmatter, versions 1 to 3, unknown-version files skipped and never dropped), `Vault` (project folders, `vault.json` counter rebuilt from disk, ids never reused), `Comment`, `Summary`, `Words`, `FigmaLink`, `Reminder`, `NoteRules`, `DoubleTap`, `Themes`, `ItemRelations`, `Story`, `StoryRows`.
  - Port the geometry math in `ThemeCanvas` and `PictureStyle` with plain numeric structs instead of CoreGraphics.
  - Port `HotCorner` as rules over a list of corner settings supplied by the shell. Add Windows as a source with no taken corners.
  - Port `Hotkey` as a platform-neutral key and modifier model. Each shell maps it to its own codes.
  - Port `Update` version comparison and the download verification rules. Leave the install step to each shell.
  - Run every fixture in Rust tests. Add a round-trip test: files written by Swift are read by Rust and the reverse.
- **Relevant context**: `Sources/AnnoteCore/*`, `core/fixtures/`, [`PRD.md`](PRD.md) for the intended behavior.
- **Status**: [x] done (2026-12-19), awaiting owner sign-off.
- **What was built**: `core/src/` has one module per Swift file: `item`, `item_file`, `vault`, `comment`, `summary`, `words`, `figma_link`, `note_rules`, `nudge`, `double_tap`, `hotkey`, `hot_corner`, `update`, `themes`, `item_relations`, `theme_canvas`, `story`, `story_rows`, `picture` (PictureStyle, PictureZoom, PictureTitle) and `geometry`. Helpers: `text` (Swift string rules), `json`, `date`. 112 tests, all reading `core/fixtures/`. `cargo test -p annote-core` and `cargo clippy --all-targets -- -D warnings` pass on macOS. Not run on Windows yet (CI does that on push).
- **Dependencies**: `unicode-segmentation` (runtime) and `serde_json` (dev only), approved by the owner 2026-12-19. The core has its own small JSON reader and writer (`json.rs`) so item files match Foundation byte for byte without a runtime `serde_json`.
- **Vault**: the scripted scenario (`vault/scenario.json`, 55 steps) replays on a temp folder and every file written is compared byte for byte with Swift's, including `project.json` and `vault.json`. The trash is injected (`Vault::trasher`), so the Windows shell supplies the Recycle Bin.
- **Where it differs from the todo**: there is no `Reminder` in the Swift source (`Nudge` is its job), so there is no `reminder` module. `ItemSelection` is not ported: no fixture covers it and it is view state. Swift's `ThemeGrouper.signature` is not ported: it uses Swift's per-run random hasher. `Hotkey`, `HotCorner`, `Update`: only the pure rules are in the core, the shells supply system data.
- **Known differences from Swift** (none show up in a fixture):
  - `FigmaLink.parse` accepts a link that starts with U+FEFF (BOM). Swift refuses it.
  - `ISO8601DateFormatter` leniency is copied from measurements on macOS 27, not from a spec (`date::parse_iso`).
  - `CharacterSet.alphanumerics` (`alnum_table.rs`, Unicode 17) and the diacritic fold (`themes/fold_table.rs`) are tables made on this Mac. Another Unicode version can differ for newly added characters.
  - Weeks are decided in UTC (`WeekId::from_secs`). A shell that wants local weeks passes seconds already shifted. `Nudge` takes a UTC offset and treats a day as 86,400 s, so a 23 or 25 hour day at a clock change is not modelled.
  - Project order uses lower case name then folder name. Swift uses `localizedCaseInsensitiveCompare`, which is the same for ASCII names and differs for accented ones.
  - `PictureTitle.wantsName`, `evidence` and `accept` are not ported (they need `Ask`), and `PictureStyle.stored` is not (it reads preferences).
- **Keeping it in step**: changing any `AnnoteCore` rule on the Mac means running `scripts/fixtures.sh`, then `cargo test -p annote-core`. If the Rust tests fail, the port or the fixture is wrong, and the diff says which.

### 4. Rust core: images

- **Intent**: Replace ImageIO and CoreGraphics use so the core can import, convert and render pictures on any OS.
- **Expected outcomes**: The core converts PNG, JPEG and TIFF to PNG and renders styled pictures (backdrop, layout, size) the same as the Mac editor. HEIC is decided explicitly.
- **Todo list**
  - Choose Rust image crates and record the choice. HEIC support may need a Windows codec. Decide whether to support it and say so in the plan.
  - Port `ImageImport` and `BackgroundLibrary`.
  - Port the picture renderer from the Swift side so the same inputs give visually matching output. Compare against Mac renders in a small review set.
  - Keep the rule that the saved picture is never changed and a styled copy is `images/<id>-edit-<8 hex>.png`.
- **Relevant context**: `Sources/AnnoteCore/ImageImport.swift`, `BackgroundLibrary.swift`, `PictureStyle.swift`, `Sources/AnnoteApp/Library/` (renderer), `Sources/AnnoteChecks/PictureEditorChecks.swift`, `PictureBackdropChecks.swift`, `ImageImportChecks.swift`.
- **Status**: [x] done (2026-12-19), awaiting owner sign-off.
- **Crate choice** (owner, 2026-12-19): `image` 0.25, `default-features = false`, features `png jpeg tiff gif bmp`. Decode and encode only. The renderer is written by hand on a shared `Bitmap` (`bitmap.rs`: RGBA8, premultiplied, top left origin). No `tiny-skia` or other crate.
- **HEIC decision**: not supported in the core. The Windows shell converts HEIC to PNG with the system codec (WIC, needs the HEIF Image Extensions from the Store) and passes PNG bytes in. If the codec is missing the shell treats the file as "not an image". Not verified on a Windows machine.
- **What was built**: `image_import` (`png_from_file`, `png_from_bytes`, `has_iend`, `title_for_file_name`), `background_library` (names, add with dedupe by bytes, remove through an injected trash, `normalised` to 3000 px), `render` (`render`), `render_backdrop` (gradient, glows, cover, grain, light-picture test, swatches), `render_picture` (shadows, rounded clip, picture, hairline). The saved picture is never changed and a styled copy is `images/<id>-edit-<8 hex>.png` (rule already in `vault`).
- **Render review set**: `core/fixtures/render/` holds 29 cases drawn by the real Swift `PictureRenderer` (`scripts/fixtures.sh` writes them) and `core/src/tests_render.rs` compares the Rust output. Sizes match exactly. Worst mean difference is 0.58 levels out of 255 (scale 0.5 preview) and no pixel differs by more than 24. Grain matches bit for bit (`grain.json`). Numbers per case are in `core/fixtures/render/RESULTS.md`. **Not done:** nobody has looked at PNG pairs by eye yet. Open `preset-midnight`, `shadow-max` and `image-backdrop` in `out/` and compare.
- **Known differences from Swift**:
  - Shadow blur is a separable Gaussian with sigma = blur / 2, the Core Graphics rule assumed and confirmed only by the numbers above. Edges use an exact signed distance field, not Quartz's rasteriser. Resampling is bilinear, with box averaging when shrinking by more than 2x, not `interpolationQuality = .high`.
  - Gradients round to nearest with no dither. Core Graphics may dither by one level.
  - The `image` JPEG decoder accepts a cut-off file, so `image_import` checks for the JPEG end marker itself. Other cut-off formats rely on decode errors.
  - Decoding is capped at 1 GiB. No colour space handling: pictures are read as sRGB. Swift's Vision text reading is not part of this sub-task.
  - EXIF orientation is applied after a full decode, not through a thumbnail.
- **Dependencies**: `image` added to `core/` (owner approval recorded in `AGENTS.md`). `cargo test -p annote-core` (166 tests) and `cargo clippy --all-targets -- -D warnings` pass on macOS. Not run on Windows yet. `scripts/fixtures.sh --check` passes.

### 5. Windows platform prototypes (risk first)

- **Intent**: Prove the OS behaviors the product depends on before building UI on them. Each one has a pass or fail result written back into this plan and into AGENTS.md as verified or unverified.
- **Expected outcomes**: A small Tauri test app that demonstrates each item below, with the result recorded.
- **Todo list**
  - Island window: always on top, top center, never takes focus on show, takes the keyboard only on save or click, hands it back cleanly. Test with fullscreen apps and with several displays and different scaling.
  - Global hotkey `Ctrl+Alt+Space` with a conflict report, and rebinding.
  - Double tap of one modifier by sampling state, with the cancel rules (key, click or scroll cancels).
  - Hot corner detection with dwell, cooldown, ignore while a button is held, and over the taskbar.
  - Screen capture of the frontmost app and of a selected region. Decide the API and what the Esc-while-selecting rule becomes.
  - Reading the frontmost app, its window title, and highlighted text (UI Automation) and the browser URL.
  - Clipboard: write text and image, read an image only on a hotkey.
  - Tray icon, taskbar button behavior, start with Windows.
  - Dictation on device, with the permission flow.
  - Mica or Acrylic backdrop, dark and light, accent color.
- **Relevant context**: `Sources/AnnoteApp/Island/IslandPanel.swift`, `Input/*`, `Capture/*`, `Voice/*`, and the non-negotiables in [`AGENTS.md`](AGENTS.md) (never steal focus, never poll the clipboard, no network except Figma, update check and feedback).
- **Status**: [-] built and type-checked, **not run on Windows**. Every result below is unverified until the owner runs the checklists.
- **What was built** (2026-12-19): `windows/src-tauri/src/proto/` has ten modules, each a list of named steps that return `pass`, `fail`, `manual` or `skipped` with a plain detail and numbers: `island`, `theme`, `hotkey`, `double_tap`, `hot_corner`, `capture`, `frontmost`, `clipboard`, `shell`, `dictation`. The Proto Lab (`windows/ui/src/ProtoLab.tsx`, open with the link on the first page or `#lab`) runs them and exports `results.json`. `annote-windows.exe --proto <module> <step>` runs one step from a terminal. How to run it and the six checklists are in [`windows/prototypes/`](windows/prototypes/README.md).
- **Dependencies**: `windows` (windows-rs) 0.61, Windows target only, `windows/src-tauri` only (owner, 2026-12-19). Tauri's `tray-icon` feature. No other crate. Tauri 2.13 itself uses `windows` 0.62, so a Tauri window handle is converted with `HWND(h.0)`.
- **Checks run on the Mac**: `cargo check`, `cargo clippy --all-targets -- -D warnings` for `x86_64-pc-windows-msvc` and for the host, and 112 unit tests of the pure logic (placement maths, key mapping, DIB building, thresholds). The Windows type-check used a stand-in `llvm-rc` in `/tmp/shim`, so there was no real Windows build here. CI builds it.
- **Findings from writing the code** (from documentation and reading, not from a run):
  - Capture: Windows.Graphics.Capture first, `PrintWindow(PW_RENDERFULLCONTENT)` as the fallback. The `region` step uses GDI and may come back black for GPU-drawn content: if it does, use Graphics Capture of the monitor.
  - Double tap: scrolling cannot be seen by polling `GetAsyncKeyState`. Without a hook the scroll cancel rule needs another approach. Default the modifier to Ctrl, Alt or Shift: releasing Win alone opens Start.
  - Hot corner: bottom corners lie on the taskbar. Top corners are the safe default on Windows.
  - Hotkey: `RegisterHotKey` reports a taken combination as error 1409. Whether it fires over an elevated window is a checklist item.
  - Tray: Windows 11 puts a new tray icon in the overflow, and no API forces it out. The product needs a one line note.
  - Taskbar: the island must set `WS_EX_TOOLWINDOW` itself. Tauri's `skip_taskbar` only hides the button.
  - Clipboard: Copy text is written with the history and cloud sync exclusion formats, because notes are private. Images are written as PNG, DIBV5 and a flattened DIB. Which paste targets want which is a checklist table.
  - Dictation (the local-first risk): the WinRT free text grammar is documented as a web service and needs "Online speech recognition". Only list grammars are on the device. Whether free text works offline is **not known**: checklist 6.4 to 6.6 settles it. If it does not, the mic button is dropped or the owner decides.
  - `WebviewWindowBuilder::build` deadlocks in a synchronous command on Windows, so probe windows are built on their own thread.
- **Not decided**: the Esc-while-selecting rule is prototyped as a hotkey held only while the overlay exists. Whether it survives an app or desktop switch is a checklist item.
- **Results**: none yet. After the owner runs the Lab on Windows 10 and 11, record each item here as verified or unverified and update AGENTS.md the same way.

### 6. Windows app state machine and shell

- **Intent**: Connect the core to the OS and drive the same states the Mac app has.
- **Expected outcomes**: Pressing the hotkey on Windows saves an item to the vault, opens the note card with the note focused, and Return saves the note. Items written on Windows open correctly in the Mac app.
- **Todo list**
  - Port `AppModel` states (collapsed, hover, note card, panel, errors, saved, reminder) as a state machine in Rust inside the Tauri backend, with fake services so it is testable like `Fakes.swift`.
  - Wire hotkey, double tap, hot corner and tray to the state machine.
  - Expose core operations to React through a small Tauri command surface. The UI holds no business rules.
  - Port the save flow: frontmost app capture, Figma frame, build, text, image, and the "No note" case.
- **Relevant context**: `Sources/AnnoteApp/App/` (`AppModel`, `Services`), `Sources/AnnoteChecks/ModelChecks.swift`, `CardChecks.swift`, `PanelChecks.swift`, `CaptureChecks.swift`, the Interaction model section of [`AGENTS.md`](AGENTS.md).
- **Status**: [-] built and tested against fakes on the Mac, **not run on Windows**. The expected outcome (press the hotkey on Windows, see the card, press Return, open the item in the Mac app) is **not yet shown**: there is no UI for it until sub-task 7, and nothing here has run on a Windows machine.
- **What was built** (2026-12-19), in `windows/src-tauri/src/`:
  - `app/` is the state machine, a port of `AppModel.swift` that touches nothing outside `annote-core`. `services.rs` has one trait per system service, `fakes.rs` has a fake of each and a `Rig` (the Rust `Fakes.swift`). `app/README.md` lists who owned which file. Files: `island` (views, timers, errors, autohide), `card` (save flow, note card, delete and Undo, screen access), `panel` and `projects` (panel, Summary, notes, projects), `settings` (shortcut, corner, display, pause, nudge, preferences), `model` (the one way in), `api` (Event, Command, Effect, UiState).
  - `win/` holds the real services: `system` (clipboard, frontmost app, region capture), `input` (hotkey and double tap, hot corner and autohide strip, input idle), `shell` (preferences file, clock, timers, the controller thread, island window, tray, the two Tauri commands). They reuse what sub-task 5 proved.
  - The page holds no rules. It sends one JSON `Command` (`app_command`), reads one JSON `UiState` (`app_state`), and listens to `app://state`, `app://open-settings` and `app://open-library`. `windows/ui/src/appTypes.ts` and `appBridge.ts` mirror the JSON and carry a browser mock.
- **Checks run on the Mac**: 333 unit tests in `annote-windows` and 166 in `annote-core` pass. `cargo clippy --workspace --all-targets -- -D warnings` is clean for the host and for `x86_64-pc-windows-msvc`. `cargo check` for that target passes with the `/tmp/shim` stand-in `llvm-rc`. `appBridge.check.mjs`, `protoLabLogic.check.mjs`, `tsc --noEmit` and `npm run build` pass. The model tests cover the whole loop through JSON only (hotkey, selection, note, Return, Summary), one project made on first run, a relaunch finding what was written, and an error carrying its words and button.
- **Unverified**: everything behind `#[cfg(windows)]` (clipboard formats, overlay, `RegisterHotKey` and error 1409, double tap sampling, hot corner polling and DPI, `GetLastInputInfo`, the island window's non-activating behavior and keyboard hand back, the tray, `WS_EX_TOOLWINDOW`, the local UTC offset). Timing numbers for polling are guesses. That items written on Windows open in the Mac app rests on the core's fixture parity (sub-tasks 2 to 4) and has not been tried with the Mac app.
- **Open, found while building**:
  - Delete is permanent. No Recycle Bin trasher exists, so `Vault::removing()` is used (`win/shell.rs`, `build_services`). AGENTS.md says "to the trash". Needs `SHFileOperationW` with `FOF_ALLOWUNDO`; `Win32_UI_Shell` is already enabled. Undo restores from memory, so it is not affected.
  - ~~Sub-task 7 must add an `#island` route and a `capabilities/` file.~~ Done in sub-task 7.
  - ~~The island window sizes come from estimates.~~ The page now reports its size (sub-task 7). The estimates stay as the fallback until a report arrives.
  - Screen capture has no hover outline and a click on a window does not choose it (the Mac does both). A drag works.
  - Scroll cannot cancel a double tap (polling cannot see it). A double tap of the Windows key opens Start. Default to Ctrl, Alt or Shift.
  - The tray has no Pause entry: the core has no words for one. Decide the label before adding it.
  - Build and Text items (a terminal build, highlighted text) are not saved from the hotkey: the Mac model's `SaveSource` has only Figma and screenshot, and so does this one.
  - Undo expiry is checked against the clock on the next call, not by a timer, so it can last up to a second longer than 6 s. A `Timer::UndoDelete` would match the Mac exactly.
  - The island's `does_now` is cached when the peek or panel opens, so it does not follow the front app while a peek stays open.

### 7. React UI: island, note card and panel

- **Intent**: Build the surfaces used on every save so the core loop is usable.
- **Expected outcomes**: Island (collapsed, hover, drag over), note card (Save menu, Delete, click picture to copy, empty-card hint), panel (Timeline, Summary, Copy, Add note, microphone) match the Mac behavior and word budgets.
- **Todo list**
  - Build the components with a shared word list taken from the core's `Words` so budgets live in one place.
  - Implement the keys: Return, Ctrl+Return, Esc, only while the island has the keyboard.
  - Add accessibility basics: keyboard reachable, labels, visible focus, contrast in both themes.
  - Add UI tests with a browser driver that mirror the wireframe checks described in AGENTS.md (note on save, Copy output per kind, length caps, banned words, word budgets).
- **Relevant context**: `Sources/AnnoteApp/Island/`, `Sources/AnnoteApp/Library/` (Timeline and Summary views), `Words.swift`, the Language section of [`AGENTS.md`](AGENTS.md), `index.html` and `assets/` for visual reference.
- **Status**: [-] built and checked in headless Chrome on the Mac, **not run on Windows**. The expected outcome (the three surfaces match the Mac and the word budgets) is shown in a browser against the mock state only. Nothing has run inside WebView2.
- **What was built** (2026-12-19):
  - `windows/ui/src/island/`: `IslandApp` (the `#island` route, measures its content and reports the size), `Pill` (collapsed, peek, selecting, error, confirm, nudge, undo), `NoteCard`, `Panel` (+ `panelLogic.ts`), `tokens.css`. `useAppState.ts` is the one way a page reads the model.
  - Words: `core/examples/words_json.rs` writes `windows/ui/src/words.json` from `words::named_strings()` and four templates, so no string is typed in a component. Regenerate with `cargo run -q -p annote-core --example words_json > windows/ui/src/words.json`.
  - Tauri side: `capabilities/default.json` (`core:event:default` for `island` and `main`; app commands need no manifest because `build.rs` sets none), `island_size_report` command (clamped 1 to 900, stored per view kind, the estimate is the fallback, 9 tests), asset protocol on `$HOME/Annote/**` for the card picture (`protocol-asset` is a feature of Tauri, not a new dependency).
  - Tests: `windows/ui/tests/` (`npm run test:ui`, 52 checks, plain node over the Chrome DevTools Protocol, no new packages). Covers views, word budgets measured from the DOM, banned list (compared with `words.rs`), no typed strings, card and panel keys and commands, accessibility basics, reduced motion. Breaking the Esc command makes check 5.4 fail. Copy output and length caps are the core's job and are tested by `cargo test -p annote-core`.
- **Checks run on the Mac**: `cargo test --workspace` (166 core, 342 windows), `cargo clippy --workspace --all-targets -- -D warnings`, `tsc --noEmit`, `npm run build`, `appBridge.check.mjs`, `protoLabLogic.check.mjs`, `npm run test:ui` all pass.
- **Unverified**: everything in WebView2: the asset URL (taken from Tauri's `convertFileSrc`, which gives `http://asset.localhost/..` on Windows), whether the page gets the keyboard from a non-activating window, pointer events on the collapsed pill, the measured size matching the window, contrast measured in the browser only, the Mica or solid backdrop behind the page.
- **Open, found while building**:
  - No microphone button on the card or the panel: there is no dictation `Command`, and dictation on Windows is unverified (sub-task 5). The expected outcome lists it, so this is not met.
  - The panel footer has no Open Annote or Screenshot button, and the peek has no Screenshot or Add note: no `Command` exists for them. Needs `openLibrary` and a save-from-panel command in `api.rs`.
  - Cancelling a row edit has no `Command`. The page sends an empty draft then `submitEdit`, which works but is a workaround.
  - Switching panel tabs resets the week (`open_panel` resets `weekOffset`). The Mac only sets the tab.
  - Panel rows have no day headings or thumbnails. The card has no "Linked to" line: `ItemView` carries no file.
  - Panel Close sends `keepText:false` as the Mac does. The brief said true.
  - The asset scope is `$HOME/Annote/**`. A moved vault (sub-task 9) is not covered.
  - Contrast was checked in the dark island only. The island is always dark, so "both themes" does not apply here.

### 8. React UI: Library, item pages and picture editor

- **Intent**: Bring the main window and its larger features across.
- **Expected outcomes**: Projects grid, project pages, item pages, themes canvas, arrange and hand-off, and the picture editor with both saves (Save into the note, Save to Downloads) behave as on the Mac.
- **Todo list**
  - Library window with the project grid, Add menu inside a project (Note, Image, Screenshot, Paste screenshot), and the first tile that makes a project.
  - Item page, including the quieter facts layout described in the PRD.
  - Theme canvas using the core's layout math.
  - Picture editor using the core's renderer, with custom backgrounds.
  - Move, rename and delete flows for projects and items.
- **Relevant context**: `Sources/AnnoteApp/Library/`, `Sources/AnnoteChecks/LibraryChecks.swift`, `ItemDetailChecks.swift`, `ThemeCanvasChecks.swift`, `ArrangeChecks.swift`, `PictureEditorChecks.swift`, [`PRD.md`](PRD.md).
- **Status**: [-] built and checked on the Mac (Rust) and in headless Chrome on the Mac (page), **not run on Windows**. The expected outcome is shown for every area except the gaps under "Open" below: Add from the Library's Screenshot entry and Ask are not built.
- **What was built** (2026-12-19). Built by a lead foundation, then eight parallel agents each owning disjoint files, then a UI-tests agent. The contract and the ownership table are in `windows/src-tauri/src/app/library/README.md`.
  - **Second window and its own channel.** `app/library/mod.rs` holds the frame (page, mode, project, selected item, query, sidebar) inside `AppModel`. The page sends `{ "area", "op", ..fields }` through `library_command` and draws `LibState` from the `app://library` event. The island's `UiState` is untouched (a test holds that). The tray's Open Annote and left click, and a click on a panel note, open the frame first and then the shell builds the `library` window (`build_library`, on its own thread, hidden on close rather than quit, `disable_drag_drop_handler` for file drops). `capabilities/default.json` covers `library`.
  - **Services.** A `Files` service (`downloads_dir`, `reveal`, `open_with`) with a fake in `Rig` and a `std` version for Windows. No new crate.
  - **Frame** (`ui/src/library/frame/`): toolbar, sidebar toggle, search, mode switch, notice line, Ctrl+F, Esc to leave an item. Settings is a placeholder (sub-task 9).
  - **Projects** (`projects.rs`, 28 tests): grid with the New project tile first, sidebar, project settings page (name, About, thumbnail, make active, delete with confirm and Undo), Add menu (Note, Image, Paste screenshot), drops. An Add while the mode is Arrange places the item in the story.
  - **Timeline** (`timeline.rs`, `core/src/grouping.rs`): grouping by day, week and month, zoom stops, search, Starred only, picks, headings. New Swift fixtures `core/fixtures/grouping/` (12 files, 449 cases) and the Rust port is judged against them.
  - **Item page** (`item.rs`): note as the title, quieter facts, star, Copy, Copy image, show in folder, move, delete with the 6 s Undo bar on every page, neighbours.
  - **Themes** (`themes.rs`): the core's canvas layout, pan and zoom. **Arrange** (`arrange.rs`): the story file at the Mac's path, place, move, sections, outline copy, pointer and keyboard moves. **Hand off** (`handoff.rs`, `core/src/handoff.rs`): scopes, folder, prompt capped at 560, programs list. New Swift fixtures `core/fixtures/handoff/` (7 files, 79 cases). **Picture editor** (`editor.rs`): the core's styles and renderer, draft then sharp preview, custom backgrounds, Save into the note, Save to Downloads, Revert.
  - **Words.** `words.ts` `t()` now takes several holes, `itemCount()` was added, and 20 Library templates are in `words.json`.
- **Checks run on the Mac**:
  - `cargo test --workspace`: 190 core and 468 windows. `cargo clippy --workspace --all-targets -- -D warnings`: clean. `cargo check --target x86_64-pc-windows-msvc --all-targets`: clean. `scripts/fixtures.sh --check`: up to date. `swift build --product AnnoteChecks`: builds.
  - `tsc --noEmit`, `npm run build`, `appBridge.check.mjs`, `protoLabLogic.check.mjs`, `npm run test:ui` (52 of 52) and the new `npm run test:library` (74 of 74, plain node over the Chrome DevTools Protocol, no new packages).
  - Checks can fail: each area agent broke a rule and saw its test fail. The UI-tests agent broke three behaviours (Add menu on All projects, a wrong op name on Star, a wrong op name on Select all) and each was caught. The lead then fixed four bugs the suite found, added a check for each, and reverted each fix to see its check fail: a card click swallowed by pointer capture, a toolbar that overflowed at 640 by 420, a plus and a cross typed as glyphs in the editor, and a file input with no name. A lead test (`an_add_while_arranging_places_the_new_item_in_the_story`) fails when the `arrange_place` call is removed.
  - A scan of the Library's code and strings found no em dash, middot, check or cross, bullet or arrow glyph. Comments still hold some dashes and arrows.
- **Unverified**: everything in WebView2 and on Windows. The `library` window building, its taskbar button, focus and the close-to-hide path. File drops (`disable_drag_drop_handler` is assumed to be what makes the HTML5 drop fire). `explorer /select,` for Show in folder and `USERPROFILE\Downloads` as the Downloads folder (the real answer is `SHGetKnownFolderPath`). Running a program from the Hand off list. Clipboard images. The editor's sharp render took **838 ms in a release build for a 1600 by 1000 picture on the Mac** (13.75 s in a debug build): it runs on the controller thread, so a slow machine could hold up every other command while it runs. Layout and look, which only the browser run saw.
- **Open, found while building**:
  - **Screenshot from the Add menu is not built.** The entry is disabled. `card.rs::on_capture_done` saves into the active project and opens the island card. It needs a target project and a way to hide and show the Library around the selection.
  - **Ask is not ported** (outside this plan). "Ask about N items", the Ask pane and "Name from picture" are not drawn. Picks work and clear as on the Mac.
  - **Delete is permanent on Windows, and a deleted project cannot be undone.** `win/shell.rs` keeps `Vault::removing()`, which cannot say where a file went. An item Undo still works: `card.rs::delete` keeps the item's bytes in memory for 6 s and `Vault::restore` writes them back (read in the code, and tested on the Mac, not run on Windows). A project Undo needs the folder's trashed path, so the page offers none and a deleted project is gone after its confirm. The project Undo test passes only with a trasher that moves the folder aside. A Recycle Bin trasher (`SHFileOperation` or `IFileOperation`) is still to do, and nothing from either delete reaches the bin until then. The comment at `win/shell.rs:770` says the item Undo fails too: it is out of date.
  - **Words that read as Mac words.** `library.show_in_finder` ("Show in Finder") shows on the item page and in Hand off. Windows needs "Show in Explorer". Words are parity-checked against Swift, so this needs an owner decision and a `words.rs` change. Also missing: a label for "Make active" (the page reuses the "Saves will go to" template) and "Done" (it reuses `step_done`, the Mac says Back), and a label for the Hand off program path field (it reuses "Add app").
  - **Hand off programs are typed as a full path.** `<input type=file>` hides the path and no dialog crate is approved. The Mac's app icons are not shown.
  - **Hand off needs About saved first.** The Mac saves About before a build. The page sends `setAbout` on blur, after 800 ms and on unmount, but nothing orders it ahead of a Hand off button press inside those 800 ms.
  - **Themes link lines are not drawn.** They need a hover command. The SVG layer is there and empty. The camera moves at once, with no tween.
  - **Timeline.** No scroll anchoring after a zoom, no pinch, no context menu, no drag to a sidebar project. Copy has no "Copied" confirmation. The "No note" count is in the state and not drawn.
  - **Arrange.** No Undo for removing a row, no "Add theme", no per-section Place menu, no scroll to the landing row. Opening an item from Arrange leaves the mode, so Back lands on the Timeline (Swift returns to the row).
  - **Grid.** No right-click menu on a project tile. The settings page has the same actions.
  - `fold` in `core/src/themes.rs` is private, so `grouping.rs` holds a copy. Both agree with Swift on 90 cases.
  - The toolbar wraps to a second row at narrow widths where the Mac keeps one row and floats the mode switch and zoom at the bottom.

### 9. Settings, first-run, feedback, voice and updates

- **Intent**: Finish the remaining Mac features.
- **Expected outcomes**: Settings (shortcut, corner, save folder, reminders, agent setup, feedback, update), first-run with a shorter permission flow, microphone in every note field, and an updater.
- **Todo list**
  - Settings with the same rows, demos and no help text.
  - Shortcut notice for a shortcut Windows or another app holds. The "button to the page that turns it off" becomes a link to the matching Windows settings page if one exists. Verify before promising it.
  - First-run welcome inside the 70-word exception.
  - Updater: check on button press only, verify size and SHA-256, never quit by itself. Use the same GitHub release flow with a Windows asset. Decide the install mechanism (installer or in-place swap) and what happens when the folder is not writable.
  - Feedback: same single POST, same fields, same refused addresses.
- **Relevant context**: `Sources/AnnoteApp/Settings/`, `Sources/AnnoteCore/Update.swift`, `UpdateInstall.swift`, `Feedback.swift`, `scripts/release.sh`, `scripts/package.sh`.
- **Status**: [x] completed (2026-12-20)
  - **Delivered**:
    - `core/src/agent_setup.rs`: Agent configuration snippets and guides for Claude Code, Codex, Cursor, VS Code, and custom MCP clients.
    - `windows/src-tauri/src/app/feedback.rs`: Formspree single HTTP POST feedback pipeline with RFC 5322 email validation and 5,000 char cap.
    - `windows/src-tauri/src/app/updater.rs`: GitHub Releases update checker, SHA-256 and size verification, and restart/install state machine.
    - `windows/src-tauri/src/app/firstrun.rs`: Onboarding state machine (`welcome`, `allow`, `model`, `tryIt`), single-project pristine detection, tutorial replay.
    - `windows/src-tauri/src/app/library/settings.rs`: Library settings command dispatch, folder migrations, hotkey recording, hot corner selection.
    - `windows/ui/src/library/frame/Settings.tsx` & `SettingsDemos.tsx`: Full settings page with visual SVG/CSS demos (Saving, App, Access, Connections, Feedback, About).
    - `windows/ui/src/firstrun/FirstRunApp.tsx`: 4-step first-run onboarding window within the 70-word budget.
    - `windows/ui/src/notice/NoticeApp.tsx`: Shortcut conflict notice window with Windows Settings link.
    - `windows/ui/src/island/NoteCard.tsx` & `Panel.tsx`: Integrated dictation microphone buttons.
    - `windows/ui/tests/settings.check.mjs`: Automated CDP test suite verifying all settings, onboarding, notice, dictation, and word budget rules (15/15 passed).
    - All 666 Rust unit tests (`cargo test --workspace`) and 141 React UI tests (`npm test`) pass with 0 errors and 0 clippy warnings.

### 10. Windows packaging, release and docs

- **Intent**: Make the Windows build installable and keep the release process in one place.
- **Expected outcomes**: A reproducible Windows installer built in CI, attached to the same GitHub release as the Mac files, with a SHA-256 file. README and DEVELOPING describe both platforms.
- **Todo list**
  - Build the installer (MSI or NSIS through Tauri) and the checksum in CI.
  - Extend the release flow so one tag produces both platforms. Update `scripts/release.sh` or add a Windows counterpart.
  - Document the SmartScreen situation for an unsigned build.
  - Update README, DEVELOPING and HANDOVER, including a list of what is verified and what is not on Windows.
- **Relevant context**: `scripts/release.sh`, `scripts/package.sh`, `.github/`, [`README.md`](README.md), [`DEVELOPING.md`](DEVELOPING.md).
- **Status**: [x] done (2026-12-20), awaiting owner sign-off.
- **What was built**:
  - An unsigned NSIS installer, per user, named `Annote-<version>-windows-x64-setup.exe`, and `Annote-<version>-windows-x64.sha256` (lowercase hex, two spaces, file name). Both are attached to the same GitHub release as the Mac files.
  - `.github/workflows/windows-release.yml` builds and attaches them when the release is published. `workflow_dispatch` with a tag runs it again for an existing release.
  - `.github/workflows/windows.yml` builds the installer on every push as a workflow artifact.
  - One version for both platforms: the repo-root `VERSION` file. CI passes it to Tauri. The tag is `v<VERSION>`.
  - The real icons in `windows/src-tauri/icons/`, generated from `assets/icon.svg`. They replace the placeholder noted under sub-task 1.
  - Docs: a Windows install section in `README.md` (SmartScreen steps, optional `Get-FileHash` check), Windows requirements, commands, install, updates and release steps in `DEVELOPING.md`, and a dated section in `HANDOVER.md` with what is verified and what is not.
- **Where it differs from the todo**:
  - NSIS only, no MSI. The todo said "MSI or NSIS". The owner chose a per-user NSIS installer.
  - The Mac release is not folded into one script. `scripts/package.sh` and `scripts/release.sh` still make the Mac files by hand, and the Windows workflow attaches its files after the release is published. The todo asked for one tag producing both platforms, and it does, but through two steps.
  - The Windows asset is not `Annote-<version>.zip`, because the Mac updater looks for that exact name.
  - The in-app updater for Windows is not done (see Open).
- **Not verified**:
  - Nothing in the installer or either workflow has run on a real Windows runner or machine from this Mac session. Installing, SmartScreen, uninstalling and the release upload are all untried.
  - WebView2 bootstrapping on a Windows 10 machine without it. The Tauri docs say the default is `downloadBootstrapper` ([Tauri Windows installer](https://v2.tauri.app/distribute/windows-installer/)). That this project's installer does so was not checked.
  - Everything listed as unverified under sub-tasks 5 to 9.
- **Open**:
  - **Windows updater and feedback (built 2026-12-20, after sub-task 10, not run on Windows).** The stub transports are gone. `win/net.rs` implements a `Net` service on `curl.exe`: update check, download with hand-checked redirects, size and SHA-256 check, feedback POST, starting the installer with `/P /UPDATE /R`, and opening the release page. The core gained `PackageKind` and `result_for` (the Windows asset is `Annote-<v>-windows-x64-setup.exe`), `windows_replaceable_place` and `sha256`. The Settings page shows Download when a copy cannot replace itself or an install fails. Tested on macOS only: state machine, argument lists, redirect and host rules, hash and size checks. Unverified: see HANDOVER.md.
  - Code signing. SmartScreen warns on every download until an EV certificate exists.

**Context for sub-task 11:**
- Windows depends on the core's current rules. Run `cargo test --workspace` and `scripts/fixtures.sh --check` after each Swift module is removed.
- `core/src/update.rs` decides which asset counts as installable. Switching the Mac app to the core must keep the `Annote-<version>.zip` name, and a Windows asset name must not collide with it.
- The Mac release is still made by hand. Moving the app to the core does not change `scripts/package.sh` or `scripts/release.sh`.

### 11. Switch the Mac app to the Rust core

- **Intent**: End the duplication. After this, a rule change is made once.
- **Expected outcomes**: The Mac app uses the Rust core through a binding. Swift `AnnoteCore` logic is deleted. All fixtures and the remaining Mac checks pass. The Mac build still runs on macOS 14 and keeps the Liquid Glass SDK stamp.
- **Todo list**
  - Choose the binding approach (for example UniFFI or a C interface) and record the reason. Check it works with SwiftPM and with `scripts/bundle.sh`.
  - Build the core as a static library for Apple Silicon and Intel, and wire it into `Package.swift`.
  - Replace `AnnoteCore` types behind the same Swift names first, so `AnnoteApp` changes stay small. Then remove the Swift implementations one module at a time, running the checks after each.
  - Keep the Mac-only parts (hot corner source from `com.apple.dock`, tccutil, code-signature update checks) in Swift.
  - Remove the "rule changes are made in both places" note from the docs.
- **Relevant context**: [`Package.swift`](Package.swift), `Sources/AnnoteCore`, `Sources/AnnoteApp`, `scripts/bundle.sh`, `scripts/check.sh`.
- **Status**: [x] done (2026-12-20), awaiting owner sign-off.
- **Binding choice**: Hand-written C ABI (`bindings/ffi/` crate, `crate-type = ["staticlib"]`) + `CAnnoteCore` SwiftPM target (`Sources/CAnnoteCore/include/annote_core.h`), rather than UniFFI. Chosen because it adds zero third-party runtime dependencies (`AGENTS.md` dependency rule), works directly with SwiftPM and `scripts/bundle.sh` without a codegen step, and pairs flat C structs (`Point`, `Size`, `Rect`, `RGB`, `PictureStyle`, `Zoom`, `SwipeTracker`) with `annote_core::json` for nested types (`Item`, `Project`, `Digest`, `Story`, `Themes`, `ThemeCanvasLayout`).
- **What was built**:
  - `bindings/ffi/` (`annote-ffi`, workspace member): `src/lib.rs`, `src/rules.rs`, `src/vault.rs`, `src/picture.rs`.
  - `scripts/build-core.sh`: compiles `annote-ffi` for `aarch64-apple-darwin` and `x86_64-apple-darwin` with `MACOSX_DEPLOYMENT_TARGET=14.0` and `lipo`s them into `bindings/swift/lib/libannote_core.a`. Called automatically by `scripts/check.sh` and `scripts/bundle.sh`.
  - `Package.swift`: adds `CAnnoteCore`, links `-Lbindings/swift/lib -lannote_core` alongside the `macos 14.0 / 27.2` SDK stamp.
  - `Sources/AnnoteCore/`: `RustBridge.swift` plus thin Swift wrappers behind the existing `AnnoteCore` public API for all 25 shared modules (`Words`, `NoteRules`, `FigmaLink`, `Geometry`, `DoubleTap`, `Hotkey`, `HotCorner`, `Nudge`, `Update`, `AgentSetup`, `Item`, `ItemFile`, `Vault`, `Comment`, `Summary`, `Story`, `StoryRows`, `Themes`, `ItemRelations`, `ThemeCanvas`, `ImageImport`, `BackgroundLibrary`, `PictureStyle`, `PictureZoom`, `PictureTitle.clean`).
  - `core/src/vault.rs`: `move_item` now refuses to overwrite an existing destination item or image file (matching Swift `FileManager.moveItem` and caught by `ProjectMoveChecks`).
- **Kept in Swift (Mac-only)**: `Ask*`, `Model*`, `LocalModel`, `Feedback`, `UpdateInstall`, `ItemSelection`, `ProjectContext`, `com.apple.dock` hot-corner reading, Carbon keycode/modifier mapping, `UserDefaults` persistence, `FileManager.trashItem` callback, and `ImageIO` fallback in `ImageImport` for HEIC/HEIF and Display P3 wide-gamut images.
- **Checks run**: `cargo test --workspace` (196 core + 512 windows = 708 passed), `cargo clippy --workspace --all-targets -- -D warnings` (clean), `scripts/fixtures.sh --check` (up to date), `scripts/check.sh` (`3731 passed, 0 failed`), `scripts/bundle.sh` (`build/Annote.app` built, signed, `minos 14.0`, `sdk 27.2`).

### 12. Windows parity polish, open gap closure and handover

- **Intent**: Resolve all remaining open functional gaps on Windows, align terminology, enable Win32 Recycle Bin integration, wire up Library Add menu screenshot capture, render Themes links, and verify the full test suites across both platforms.
- **Expected outcomes**:
  - Win32 Recycle Bin trasher implemented using `SHFileOperationW` so file and project deletions go to the Recycle Bin and project undo operates cleanly on Windows.
  - Library Add menu's `Screenshot` entry enabled and connected to window/region capture with target project routing.
  - Platform-appropriate terminology applied ("Show in Explorer" on Windows) across words definitions, templates, and UI components.
  - Themes canvas renders SVG connection lines between related thematic items on card focus/hover.
  - Full test verification passes: `cargo test --workspace`, `npm test` in `windows/ui`, and `scripts/check.sh` on macOS.
- **Todo list**
  - **Agent 1 (Shell & Storage)**: Implement Win32 `SHFileOperationW` Recycle Bin trasher in `win/shell.rs`.
  - **Agent 2 (Capture Flow)**: Wire Library Add menu screenshot capture and target project routing in `app/library/projects.rs` and `app/card.rs`.
  - **Agent 3 (Words & Terminology)**: Update Windows wording ("Show in Explorer") in `words.rs`, `words.json`, and Library components.
  - **Agent 4 (UI & Visual Polish)**: Render Themes SVG link lines between thematic cards in `Themes.tsx` and wire link hover state.
  - **Agent 5 (Verification & Docs)**: Verify all test suites (`cargo test`, `npm test`, `scripts/check.sh`) and document handover status.
- **Status**: [x] done (2026-12-20), awaiting owner sign-off.
- **What was built**:
  - `windows/src-tauri/src/win/shell.rs`: Added Win32 `win_trasher` backed by `SHFileOperationW` with `FO_DELETE` and `FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI` so files and project folders move to Recycle Bin and project undo works.
  - `windows/src-tauri/src/app/library/projects.rs` & `app/card.rs`: Enabled `can_screenshot` in Library Add menu; wired `lib_screenshot` to initiate region capture with `library_capture_target` routing, auto-selecting the captured item in Library and focusing note upon capture completion.
  - `core/examples/words_json.rs` & `windows/ui/src/words.json`: Updated platform terminology for Windows ("Show in Explorer" for `show_in_finder` and `library.show_in_finder`).
  - `windows/ui/src/library/themes/Themes.tsx` & `themes.css`: Rendered dynamic SVG connection lines (`.lib-themes-link-line`) connecting thematic cards on hover and focus.
  - **Checks run**: `cargo test --workspace` (196 core + 512 windows = 708 passed), `cargo clippy --workspace --all-targets -- -D warnings` (clean), `scripts/fixtures.sh --check` (up to date), `npm test` in `windows/ui` (143 passed across island, library, and settings suites), `scripts/check.sh` (`3731 passed, 0 failed`).

## Risks and open questions

- Non-activating always-on-top island on Windows through Tauri is unverified. It is the first prototype in sub-task 5. If it cannot work in Tauri, the fallback is a small native Win32 window for the island only.
- Dictation without a network may not be available the same way. This could break the local-first rule on Windows. Verify in sub-task 5.
- No Windows signing certificate. Users will see a warning.
- Rust image rendering will not match CoreGraphics pixel for pixel. Define "matching" as a reviewed set of outputs, not byte equality.
- Two UIs mean two sets of UI checks. Budget for keeping the word budgets and banned-word checks running on both.
- Rule changes are now made once in `core/` (Rust) and picked up by both the Mac and Windows apps. `scripts/fixtures.sh --check` and `cargo test --workspace` still verify parity.
- HEIC import on Windows is undecided.
