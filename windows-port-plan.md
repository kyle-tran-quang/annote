# Windows port plan: shared Rust core, Tauri + React on Windows

## Overview

**Goal.** Ship Annote on Windows with the same feature set as the Mac app: hotkey save, island, note card, Library, Summary, Copy, picture editor, Settings, first-run, voice and updates. A rule change (Copy templates, Summary, item format) is made once in a shared Rust core and both apps pick it up.

**Decisions (owner, this conversation)**
- Rust core, Tauri (WebView2) shell, React UI on Windows.
- Only the core is shared. The Mac UI stays SwiftUI. UI changes are made twice.
- First Windows release matches the full Mac feature set.
- Sequencing: build the Rust core first, check parity against the Swift code, ship Windows on the Rust core, then switch the Mac app to the core through a binding and delete Swift `AnnoteCore`. Until that switch, a rule change is made in both places.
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
- The icon at `windows/src-tauri/icons/icon.ico` is a 32×32 transparent placeholder. Replace it with a real Annote icon before sub-task 10.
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
- **Status**: [ ] pending

### 4. Rust core: images

- **Intent**: Replace ImageIO and CoreGraphics use so the core can import, convert and render pictures on any OS.
- **Expected outcomes**: The core converts PNG, JPEG and TIFF to PNG and renders styled pictures (backdrop, layout, size) the same as the Mac editor. HEIC is decided explicitly.
- **Todo list**
  - Choose Rust image crates and record the choice. HEIC support may need a Windows codec. Decide whether to support it and say so in the plan.
  - Port `ImageImport` and `BackgroundLibrary`.
  - Port the picture renderer from the Swift side so the same inputs give visually matching output. Compare against Mac renders in a small review set.
  - Keep the rule that the saved picture is never changed and a styled copy is `images/<id>-edit-<8 hex>.png`.
- **Relevant context**: `Sources/AnnoteCore/ImageImport.swift`, `BackgroundLibrary.swift`, `PictureStyle.swift`, `Sources/AnnoteApp/Library/` (renderer), `Sources/AnnoteChecks/PictureEditorChecks.swift`, `PictureBackdropChecks.swift`, `ImageImportChecks.swift`.
- **Status**: [ ] pending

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
- **Status**: [ ] pending

### 6. Windows app state machine and shell

- **Intent**: Connect the core to the OS and drive the same states the Mac app has.
- **Expected outcomes**: Pressing the hotkey on Windows saves an item to the vault, opens the note card with the note focused, and Return saves the note. Items written on Windows open correctly in the Mac app.
- **Todo list**
  - Port `AppModel` states (collapsed, hover, note card, panel, errors, saved, reminder) as a state machine in Rust inside the Tauri backend, with fake services so it is testable like `Fakes.swift`.
  - Wire hotkey, double tap, hot corner and tray to the state machine.
  - Expose core operations to React through a small Tauri command surface. The UI holds no business rules.
  - Port the save flow: frontmost app capture, Figma frame, build, text, image, and the "No note" case.
- **Relevant context**: `Sources/AnnoteApp/App/` (`AppModel`, `Services`), `Sources/AnnoteChecks/ModelChecks.swift`, `CardChecks.swift`, `PanelChecks.swift`, `CaptureChecks.swift`, the Interaction model section of [`AGENTS.md`](AGENTS.md).
- **Status**: [ ] pending

### 7. React UI: island, note card and panel

- **Intent**: Build the surfaces used on every save so the core loop is usable.
- **Expected outcomes**: Island (collapsed, hover, drag over), note card (Save menu, Delete, click picture to copy, empty-card hint), panel (Timeline, Summary, Copy, Add note, microphone) match the Mac behavior and word budgets.
- **Todo list**
  - Build the components with a shared word list taken from the core's `Words` so budgets live in one place.
  - Implement the keys: Return, Ctrl+Return, Esc, only while the island has the keyboard.
  - Add accessibility basics: keyboard reachable, labels, visible focus, contrast in both themes.
  - Add UI tests with a browser driver that mirror the wireframe checks described in AGENTS.md (note on save, Copy output per kind, length caps, banned words, word budgets).
- **Relevant context**: `Sources/AnnoteApp/Island/`, `Sources/AnnoteApp/Library/` (Timeline and Summary views), `Words.swift`, the Language section of [`AGENTS.md`](AGENTS.md), `index.html` and `assets/` for visual reference.
- **Status**: [ ] pending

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
- **Status**: [ ] pending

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
- **Status**: [ ] pending

### 10. Windows packaging, release and docs

- **Intent**: Make the Windows build installable and keep the release process in one place.
- **Expected outcomes**: A reproducible Windows installer built in CI, attached to the same GitHub release as the Mac files, with a SHA-256 file. README and DEVELOPING describe both platforms.
- **Todo list**
  - Build the installer (MSI or NSIS through Tauri) and the checksum in CI.
  - Extend the release flow so one tag produces both platforms. Update `scripts/release.sh` or add a Windows counterpart.
  - Document the SmartScreen situation for an unsigned build.
  - Update README, DEVELOPING and HANDOVER, including a list of what is verified and what is not on Windows.
- **Relevant context**: `scripts/release.sh`, `scripts/package.sh`, `.github/`, [`README.md`](README.md), [`DEVELOPING.md`](DEVELOPING.md).
- **Status**: [ ] pending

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
- **Status**: [ ] pending

## Risks and open questions

- Non-activating always-on-top island on Windows through Tauri is unverified. It is the first prototype in sub-task 5. If it cannot work in Tauri, the fallback is a small native Win32 window for the island only.
- Dictation without a network may not be available the same way. This could break the local-first rule on Windows. Verify in sub-task 5.
- No Windows signing certificate. Users will see a warning.
- Rust image rendering will not match CoreGraphics pixel for pixel. Define "matching" as a reviewed set of outputs, not byte equality.
- Two UIs mean two sets of UI checks. Budget for keeping the word budgets and banned-word checks running on both.
- Until sub-task 11, any rule change must be made in Swift and Rust. The fixtures catch drift.
- HEIC import on Windows is undecided.
