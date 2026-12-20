# Handover: Windows port

Written 2026-12-19, branch `windows-port-subtask-1`. Read `AGENTS.md` and `windows-port-plan.md` first. This file covers what sub-task 1 left behind, the state of each file, and what the next person needs to know before starting sub-task 2. Sub-task 2 is now done: see the section at the end.

The plan has 11 sub-tasks. Sub-tasks 1 and 2 are done. Sub-tasks 2–11 wait for owner sign-off after each. Do them in order; each is independently reviewable.

---

## What sub-task 1 delivered

| File / folder | What it is |
|---|---|
| `AGENTS.md` | Windows in scope: status, stack, layout, approved deps, signing |
| `DEVELOPING.md` | Windows requirements, signing section |
| `Cargo.toml` | Workspace root; members `core` and `windows/src-tauri` |
| `core/Cargo.toml` | `annote-core` crate, no deps, edition 2021 |
| `core/src/lib.rs` | Placeholder `version()` fn + `version_is_semver` test |
| `windows/src-tauri/` | Tauri 2 skeleton: `Cargo.toml`, `build.rs`, `src/lib.rs`, `src/main.rs`, `tauri.conf.json` |
| `windows/src-tauri/icons/icon.ico` | 32×32 transparent placeholder; replace before sub-task 10 |
| `windows/ui/` | React + Vite + TypeScript skeleton; `npm install` passes |
| `.github/workflows/windows.yml` | CI: `cargo test -p annote-core` + `cargo tauri build` |
| `.gitignore` | Added `target/`, `Cargo.lock`, `node_modules/`, `windows/ui/dist/` |

No product features exist in `core/` or `windows/` yet. Everything in the Swift sources is untouched.

---

## Verified on this machine (2026-12-19)

| Check | Result |
|---|---|
| `cargo test -p annote-core` | 1 passed, 0 failed |
| `cargo check -p annote-windows` | Finished, no errors |
| `npm install` in `windows/ui` | 68 packages, no errors |
| `cargo --version` | 1.99.1, stable-x86_64-pc-windows-msvc |
| `node --version` | v24.21.0 |

## Not verified / still needed

- **`cargo tauri build` has not run locally.** `cargo-tauri` CLI is not installed on the dev machine. The CI workflow installs it. Run `cargo install tauri-cli` before local full builds or sub-task 5 prototyping.
- **No product behavior has been tested on Windows.** All platform claims in `AGENTS.md` under Windows are marked **unverified**.
- The icon at `windows/src-tauri/icons/icon.ico` is a transparent placeholder. Replace it with a real Annote icon before sub-task 10.

---

## Dev machine state

| Thing | State |
|---|---|
| OS | Windows 10 (x86_64) |
| Rust | stable-x86_64-pc-windows-msvc, cargo 1.99.1 |
| Node | v24.21.0, npm 12.2.1 |
| `cargo-tauri` | **Not installed.** Run `cargo install tauri-cli` |
| Mac Xcode / Swift | Not available on this machine |
| Branch | `windows-port-subtask-1` |
| Remote | `kyle-tran-quang/annote` on github.com |

---

## Sub-tasks: status and what each needs

### Sub-task 2 — Parity fixtures from the Swift code
**Status:** [ ] pending. Needs owner sign-off on sub-task 1 first.

**What to do:** Run the Swift checks, identify the pure-logic ones, write a generator in `AnnoteChecks` that writes `core/fixtures/<name>/input.*` and `expected.*` as plain JSON or Markdown, and commit the files.

**Relevant files:**
- `Sources/AnnoteChecks/PRDChecks.swift` — Copy comment checks (per kind, length caps)
- `Sources/AnnoteChecks/ModelChecks.swift` — save flow, states
- `Sources/AnnoteChecks/ThemeChecks.swift`, `ThemeCanvasChecks.swift` — grouping, layout math
- `Sources/AnnoteChecks/DoubleTapChecks.swift` — timing, cancel rules
- `Sources/AnnoteChecks/ImageImportChecks.swift` — format conversion
- `Sources/AnnoteCore/ItemFile.swift` — item file versions 1–3
- `Sources/AnnoteCore/Comment.swift`, `Summary.swift`, `Words.swift`, `FigmaLink.swift`

**Key rule:** fixtures are golden files from the Swift implementation. The Rust port in sub-task 3 must produce byte-identical outputs for the same inputs. Run `scripts/check.sh` on the Mac to confirm Swift still passes before generating.

**No changes to `core/` or `windows/` are needed for sub-task 2.** Only `Sources/AnnoteChecks/` and a new `core/fixtures/` folder.

---

### Sub-task 3 — Rust core: data and rules
**Status:** [ ] pending.

**What to do:** Port the pure-logic `AnnoteCore` types to Rust. No OS calls, no image code. All fixtures from sub-task 2 must pass as Rust tests.

**Types to port (in dependency order):**
1. `Words`, `NoteRules` — string rules, length caps (280 / 140)
2. `FigmaLink` — URL parsing
3. `Item`, `ItemFile` — frontmatter r/w, versions 1–3, unknown-version files skipped
4. `Vault` — project folders, `vault.json` counter, ids never reused
5. `Comment` — Copy templates per kind
6. `Summary` — weekly rollup
7. `Reminder`, `DoubleTap` — timing rules (platform-neutral)
8. `HotCorner` — rules over a supplied list of corner states; Windows path: no taken corners
9. `Hotkey` — platform-neutral key + modifier model
10. `Update` — version comparison, download verification rules (not the install step)
11. `Themes`, `ItemRelations`, `Story`, `StoryRows` — grouping rules
12. `ThemeCanvas`, `PictureStyle`, `Geometry` — layout math with plain f64 structs (no CoreGraphics)

**Rule:** the core trait for OS services (clock, file-system root, clipboard text) uses fakes in tests, same as `AnnoteChecks/Fakes.swift`.

---

### Sub-task 4 — Rust core: images
**Status:** [ ] pending.

**What to do:** Port `ImageImport` and `BackgroundLibrary`. Choose Rust image crates and record the choice. Decide HEIC support explicitly. Port the picture renderer so the same inputs produce visually matching output (not byte-identical — CoreGraphics and a Rust renderer will differ at the pixel level).

**Files:** `Sources/AnnoteCore/ImageImport.swift`, `BackgroundLibrary.swift`, `PictureStyle.swift`, `Sources/AnnoteApp/Library/` (renderer).

---

### Sub-task 5 — Windows platform prototypes (risk first)
**Status:** [ ] pending. **This is the riskiest sub-task.**

**What to do:** Build a small throwaway Tauri test app that proves or disproves each item. Write the result back into `windows-port-plan.md` and `AGENTS.md` as verified or unverified.

**Items to prototype, in priority order:**
1. Island window: always on top, top center, never takes focus on show, takes keyboard only on save or click, hands it back cleanly.
2. `Ctrl+Alt+Space` global hotkey, conflict detection.
3. Double tap of one modifier via `GetAsyncKeyState`, with cancel rules.
4. Hot corner: dwell, cooldown, ignore while button held, over the taskbar.
5. Screen capture of frontmost app and selected region.
6. Clipboard: write text and image, read only on hotkey.
7. Frontmost app, window title, highlighted text (UI Automation), browser URL.
8. Tray icon, taskbar button, start with Windows.
9. Dictation on-device (local-first risk — verify availability).
10. Mica/Acrylic backdrop, dark/light, accent color.

**Install `cargo-tauri` first:** `cargo install tauri-cli`

---

### Sub-tasks 6–11
See `windows-port-plan.md` for the full todo lists. No prep work is needed in `core/` or `windows/` before sub-task 5. Sub-tasks 6–11 build on each other and all depend on sub-task 5's prototype results.

---

## Architecture reminder

```
core/              Rust crate — no OS calls, no UI, compiles on any target
windows/src-tauri/ Tauri backend — OS calls, hotkeys, capture, tray
windows/ui/        React UI — no business rules, all state from Tauri commands
```

The core has a trait boundary for OS services so tests run with fakes. The UI holds no business rules. Tauri commands are the only bridge.

---

## Rules that must not change

- Never steal focus unprompted. The island takes the keyboard only on save or click.
- Local-first. No network except Figma REST, the update check and the feedback POST.
- Never poll the clipboard.
- Plain files are the source of truth.
- Word budgets and banned words apply to the Windows UI too. The existing checks run against templates; add browser-driver UI checks for Windows in sub-task 7.
- Shared rules live in `core/` (Rust) and are used by both the Mac app (via `bindings/ffi` and `CAnnoteCore`) and the Windows app.

---

## Prompt for the next session

> Read `HANDOVER-WINDOWS.md`, `AGENTS.md` and `windows-port-plan.md` in this repo. Sub-task 1 is done and committed on branch `windows-port-subtask-1`. Owner sign-off is needed before starting sub-task 2. When the owner confirms, start sub-task 2: parity fixtures from the Swift code. Work only on `Sources/AnnoteChecks/` and `core/fixtures/`. Do not touch the Swift app sources or any file in `windows/`.

---

## What sub-task 2 delivered (2026-12-19)

| File / folder | What it is |
|---|---|
| `Sources/AnnoteChecks/FixtureWriter.swift` | The `--fixtures <folder>` entry point, the JSON writer, and the UTC guard |
| `Sources/AnnoteChecks/FixtureItems.swift` | Item files, Copy comments, Summary and week ids, Figma links |
| `Sources/AnnoteChecks/FixtureVault.swift` | Vault rules and a 55 step replayable scenario, note rules, hot corner, double tap, hotkey, update, nudge, words |
| `Sources/AnnoteChecks/FixtureThemes.swift` | Themes, relations, canvas, story, picture editor numbers, geometry |
| `Sources/AnnoteChecks/main.swift` | One added block: the `--fixtures` flag |
| `scripts/fixtures.sh` | Regenerates `core/fixtures/`. `--check` fails if the committed files are out of date |
| `core/fixtures/` | 105 files, 1,413 cases, and a `README.md` with the format, tolerances and unverified cases |

**Verified:** the generator builds, runs and gives identical bytes on repeated runs (`scripts/fixtures.sh --check`). It refuses to run outside UTC. `scripts/check.sh` passes: 3731 passed, 0 failed.

**Not verified:** nothing reads these fixtures yet, so no Rust code has been compared to them. The cases listed under "Unverified" in `core/fixtures/README.md` are where Foundation and a Rust crate may differ.

**For sub-task 3:**
- Read `core/fixtures/README.md` first. Floats compare to 1e-9 (positions) and 1e-12 (colours). Everything else is exact.
- Lengths are Swift grapheme clusters. Add `unicode-segmentation` to `core/Cargo.toml` (needs the owner's approval: AGENTS.md allows no new runtime dependencies without discussion). Also expected: a JSON crate for the fixtures in tests only (`serde_json` as a dev-dependency). Ask before adding either.
- `Reminder` in the plan is now `Nudge` in the code. Its fixtures are in `core/fixtures/nudge/`.
- Do not edit a fixture to pass a test. If Swift is wrong, fix Swift and run `scripts/fixtures.sh`.
- Changing any `AnnoteCore` rule on the Mac now means regenerating the fixtures, or the next Rust run will disagree.

