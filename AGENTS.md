# AGENTS.md: Annote

Annote is a lightweight app that lives at the top of the screen, in the notch on notched MacBooks and as a floating "dynamic island" pill everywhere else and on Windows. It keeps a decision log for designers so they can tell honest stories about their work (weekly updates, case studies, meeting decks, moodboards) without breaking flow.

## Architecture

Annote is a dual-platform desktop application built on a shared domain core:

1. **Shared Rust Core (`core/`):** The single source of truth for all pure domain logic, data models, vault storage, Markdown + YAML frontmatter I/O, Copy templates, weekly Summary rollup, Note rules, picture geometry and styling, updater verification, and UI words/budgets. It contains no operating system or UI framework code.
2. **Mac Target (`Sources/`):** Native SwiftUI + AppKit menu bar and non-activating panel application (`Sources/AnnoteApp/`, `Sources/AnnoteCore/`). It links to the Rust core as a universal static library (`libannote_core.a`) via a C FFI layer (`bindings/ffi/`, `Sources/CAnnoteCore/`).
3. **Windows Target (`windows/`):** Tauri 2 desktop application with a Rust backend (`windows/src-tauri/`) linking directly to `core/` and a React 18 UI (`windows/ui/`) running in WebView2.

## Status

**Rust Core:** Fully implemented in `core/` with golden parity fixtures in `core/fixtures/` and C FFI exports in `bindings/ffi/`.

**Mac:** Built as a SwiftPM project (`Package.swift`, `Sources/`, `scripts/bundle.sh`, checks in `scripts/check.sh`).

**Windows:** Tauri 2 shell and React UI (`windows/`, `windows/src-tauri/`, `windows/ui/`). Built and tested on macOS against headless browser and mocked platform layers; native Windows-specific subsystem behaviors are documented in `windows/prototypes/`.

**Dual-Platform Releases:** Releases publish artifacts for both platforms (`Annote-<version>.dmg` / `Annote-<version>.zip` for Mac, `Annote-<version>-windows-x64-setup.exe` for Windows) from the single `VERSION` file.

Decided in the wireframe: the note field on save, Copy as the only agent interaction, hot corners read from macOS, minimal copy. Not decided: nothing the wireframe asks about. What is unproven is listed under **Unverified** below.

## Product thesis (read before changing scope)

1. **Autosave beats manual capture.** Prefer sources that already keep history (Figma, git, AI-agent transcripts) over asking the user to remember. Saving by hand is the fast fallback.
2. **The unit is a decision, not an artifact.** An item is something saved plus a one-line note on why. Tools already record what changed. Annote records why.
3. **Synthesis is the hard part.** Notes roll up into a weekly Summary. A case study is the Summaries, edited.
4. **Agents need context, not a workflow.** The only agent feature is Copy: one short comment, built from where the item lives and what it is, ready to paste.

## Principles (in priority order)

- **Effortless:** saving takes under 2 seconds and one gesture. The item is saved the instant it's triggered, and the note field is already focused. The note is optional. Skipping it keeps the item and marks it "No note".
- **Minimal:** the fewest words and controls that work. No explanatory paragraphs, no help text, no settings link in the island. If a control needs a sentence to explain it, change the control. Each state has a word budget (see Language).
- **Simple:** if a feature needs a settings pane to be understood, cut it or default it.

## Interaction model

Three triggers, one destination. Every trigger ends in the same item model. Don't add a fourth without a stated need.

- **Hotkey** (default `⌃⌥Space`, rebindable, or one modifier tapped twice, owner 2026-12-12): saves what the frontmost app is showing (Figma frame, highlighted browser text, latest terminal build, otherwise a screenshot). The item is written first. Then the **note card** opens with the note field already focused: type, press Return.
- **Note card:** `Return` saves the note and the island says "Saved". `⌘Return` saves and copies the comment. `Esc` skips the note and keeps the item. Pressing the hotkey again, or clicking back into the user's app, saves whatever is typed and closes. Save is the prominent button at the bottom right, with a menu: Save and copy, or Copy only. Delete (red, bottom left) removes the item. Clicking the picture copies it and the card stays open (owner, 2026-12-12). The card stays until the person acts on it: an empty card hands the keyboard back after ~8 s and says "Click the note to type.", but never closes by itself. Island errors stay until dismissed or acted on. Only the "Saved" status and the nudge time out.
- **Library Add button (bottom right):** only inside a project, where it opens a menu (Note, Image, Screenshot, Paste screenshot). On All projects it is not drawn: the first tile of the project grid makes a project (owner, 2026-12-12). The Note entry is a note field in the Library, added on the owner's request, so treat it as a decision to confirm. Remove it by making `LibraryState.add` return nil.
- **Click the notch/island:** opens the panel (Timeline, Summary). The note field at the top is focused.
- **Click a note in the panel** (owner, 2026-12-10): a Timeline row, a Summary line or a number in the "No note" line opens that item's page in the Library window. The panel closes first and keeps anything typed or dictated, as for any click away. Add note and Copy on a row are their own buttons and do not open it. Both note fields in the panel (the top one and a row's) have the microphone, same as the note card.
- **Picking items in the Library** (owner, 2026-12-18) is not a trigger and saves nothing. Cmd-click, Shift-click, the box on a tile and Cmd-A pick items on a project's Timeline, and the one thing to do with them is "Ask about N items". Picks live in memory, are let go when the project, view, page or window changes, and are never a filter or a stored setting. Cmd-A and Esc are taken only while the Library is the key window, the Timeline is shown and no text box has the keyboard. Esc is taken only when something is picked. Don't add a bulk delete or move without a stated need: the Library's Undo holds one item. The drag box is **not built** (PRD 5.16).
- **Hot corner:** see below. Action is always "save". There is no "open panel" corner action.

Key rules, because the island is a non-activating panel:

- Esc and ⌘Return only apply while the island has the keyboard. If the user's app has it, the only live keys are Annote's global hotkeys. Never intercept anything else.
- **One exception** (owner, 2026-12-12): while a screenshot selection is up, Esc is a global key so it can cancel the selection after the person switched app or desktop. It is released the moment the selection ends. The selection itself has no timeout and survives app and desktop switches. Nothing else is intercepted.
- ⌘Q quits Annote from the app menu (owner, 2026-12-09), but only while the island does NOT have the keyboard. When the island is the key window the item turns itself off, so ⌘Q never quits mid-note. It works from the Library and Settings, which have a Dock icon and a menu. The rule is read at the keystroke (`MainMenu.islandHasKeyboard`). **Unverified:** that a person pressing ⌘Q with the island open sees nothing happen.
- Undo is a button, not ⌘Z, for the same reason.
- Never poll the clipboard. Read it only in response to a hotkey.
- **A shortcut macOS holds has a button to the page that turns it off** (owner, 2026-12-12): "Keyboard Shortcuts", in the shortcut notice window and under the Save shortcut row in Settings, for a shortcut macOS holds and for a refused attempt macOS holds. It opens System Settings, Keyboard, on the Keyboard Shortcuts section, or the Spotlight section for Spotlight. A shortcut another app holds has no button, because it is changed in that app. The names come from this Mac's Keyboard settings extension. **Unverified:** that the section link lands on that section (`open` returned 0, but nothing could be seen). If it is refused the Keyboard pane opens.
- **A double tap** (owner, 2026-12-12) is not a Carbon hotkey, so it is watched by sampling the modifier state and the key, click and scroll counters (`ModifierTapWatcher`, every 50 ms, only while it is the saved shortcut or Settings is recording). That needs no permission: a listen-only event tap needs Input Monitoring (probed: it reports itself disabled until allowed), and another grant is what keeps breaking. A key, click or scroll during a tap cancels it, so Command C never counts. It fires at the second release. **Unverified:** that the modifier state is readable while another app is in front, with a real keyboard.

## Copy: the one agent interaction

Every item has a **Copy** button (Timeline row, note card). Summary has one too. Copy puts a short comment on the clipboard. The user pastes it into Claude Code, Cursor, a chat, or a Figma comment. Nothing else.

- **Built from location and properties, by template.** No language model in v1, so the same item always gives the same text. It is derived from the item's `props`.
- **Per kind:**
  - Frame: name, size, file, page, Figma link, image path, note.
  - Build: repo, branch, changed files, note.
  - Text: site, quote, note.
  - Image: app, window, size, image path, note. A dropped file uses its file name.
  - Note: the note.
- **Item numbers** (`#112`) lead every comment so the user and the agent can refer to it.
- **Short on purpose.** Notes are cut to 280 characters and quotes to 140, ending in "..." when cut. The full note stays in the app. Tested worst cases stay under 560 characters.
- **No file is read on the agent's behalf.** An image line is a path. A coding agent can open that path. A chat app can't, so the user attaches the file themselves. This is a known limit, not solved.
- **Quotes are untrusted.** Highlighted web text goes into the comment on a labelled `Quote:` line, and the cap limits it. A page could still hide instruction-like text in a quote. There is deliberately no warning line in the comment, because that adds words to every paste. Reconsider if this proves a problem.
- **Ask reads the picture, and says what it did.** The Ask models are text only. A picture reaches one as words read by Apple Vision, labelled `On screen:`, apart from `Note:` (the person's reason) and `Saved from:`. The chain under a request shows what Annote did ("Worked for 3 seconds"), never the model's own reasoning, and holds only numbers and the model's name, so no note or picture text reaches the screen or a log through it. A name worked out from a picture is **memory only**: never written to `Item.title`, never a heading, started by the person and never in the background, and shown in italics so it reads as a guess. The answer's Copy ends with an `Entries: #117, #118` line (added on judgement, owner to confirm).
- Out of scope for v1: sending to an agent from the app, a brief folder, agents writing back into the log.

## Hot corner

Off by default. The user picks one corner. **The list of corners comes from macOS, never from the app.**

- Read the system's Hot Corner settings (`defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner`). Only corners macOS leaves free are selectable. A taken one is disabled and names the macOS action.
- If the user later gives that corner a macOS action, turn Annote's corner off and say so in the island: "Bottom left now runs Mission Control in macOS. Annote's corner is off."
- The pointer must rest in the corner ~0.4 s. It is ignored while a mouse button is held (dragging a window or file into a corner never fires) and has a ~1.5 s cooldown.
- If the user typed in the last ~2 s, the card opens **without taking the keyboard** and says "Click the note to type." A pointer gesture must never swallow a sentence.
- macOS has no API for third-party apps to register a Hot Corner action, so Annote detects the corner itself. Don't use a transparent window over the corner. It would cover things like the Apple menu.
- **Unverified:** that a global `NSEvent` mouse-moved monitor works without extra permission; the numeric values in `wvous-*-corner` (14 = Quick Note is from memory, and which values mean "free" is assumed: unset, 0 and 1); whether a corner with a modifier key (`wvous-*-modifier`) should count as taken (assume yes); how Annote learns that the user changed the setting (re-read on launch and each time the panel opens until a notification is confirmed); and detection over full-screen apps and on every display.

## Language

Plain words, short sentences. Say what a control does.

- Say "save", not "capture" or "check out". Tabs are Timeline and Summary.
- Don't use em dashes, middots as separators, or decorative symbols (✓ ✕ ● ○ ＋ ▾). Use words and real buttons. Key hints use the key's own name, in a key cap.
- No filler or hype ("seamless", "effortless", "powerful", "simply", "just"), no "AI-powered", no exclamation marks, no emoji.
- Errors say what's wrong and what to do. No apologies.
- **Settings demos** (owner, 2026-12-09, PRD 5.22): a row that needs explaining gets a small picture at the right, never a sentence. A demo carries no words, so it does not count toward a budget.
- **Word budgets** (UI words only, user text excluded): collapsed 4, hover 22, note card 16, drag over 4, nudge 20, errors 12 to 20. Panel title, tabs and footer together: 24 or fewer. The hover state says what the hotkey will save right now. The first-run welcome is the one exception, 70 (owner, 2026-12-10, PRD 5.11): it is shown once, with a video, and states what the app keeps private. The first-run model step is 42 (**assumed**, owner to confirm, PRD 5.11; the step itself was asked for 2026-12-17): it shows the Ask pane's own model rows, never a key field.

## Non-negotiables

- Never steal focus unprompted. The island is a non-activating `NSPanel`. It takes the keyboard only when the user saves with the hotkey (so they can type a note) or clicks. It never takes it from someone mid-sentence. No modal from a nudge.
- Local-first. No network calls except the Figma REST API, the update check and feedback. The update check is one GET to `api.github.com` for the latest release, and runs only when the person presses "Check for updates" in Settings. Never in the background. Installing is two more presses (owner, 2026-12-12): Update downloads the release zip from github.com (and the asset host it redirects to, nowhere else), checks its size and SHA-256 against what GitHub lists for it, and checks the app inside (bundle id, version newer than the running one, code signature, no quarantine flag). Restart swaps it in and opens it again, and the app never quits by itself, so it never closes mid-note. A copy that cannot replace itself (run from a disk image, or not in a writable folder) keeps Download, which opens the release page. Feedback (owner, 2026-12-10) is one POST of JSON to the owner's Formspree form (`Feedback.swift`), only when the person presses Send in Settings. The body is the typed message, the optional reply email and the label "Annote app". It carries no item, project name, screenshot or version, and the request refuses any address but the form's. No model calls in v1.
- Screenshots and transcripts are sensitive. Every passive source is opt-in per project. Never log their content.
- Plain files are the source of truth. The in-memory index must be rebuildable from disk.
- No third-party runtime dependencies without discussion. **Exception approved by owner (2026-12-19, `windows-port-plan.md`):** Rust (core logic and Tauri backend), Tauri (Windows shell), and React (Windows UI) are accepted for the Windows port. All three use permissive licenses compatible with MIT. **Also approved by owner (2026-12-19, sub-task 3):** the Rust crate `unicode-segmentation` in `core/` (Swift counts a `Character` as a grapheme cluster, and the Copy length caps need the same count), and `serde_json` as a dev-dependency of `core/` only, to read the fixtures in tests. Both are MIT or Apache-2.0. **Also approved by owner (2026-12-19, sub-task 4):** the Rust crate `image` in `core/` (decode and encode of PNG, JPEG, TIFF, GIF and BMP only, default features off; MIT or Apache-2.0). HEIC is not in the core: the Windows shell converts it with the system codec. **Also approved by owner (2026-12-19, sub-task 5):** the `windows` crate (windows-rs, MIT or Apache-2.0) in `windows/src-tauri` only, on the Windows target only, with the feature list limited to the APIs the prototypes use. No further runtime dependencies may be added without a new discussion.

## Multi-Platform Parity Contract

When modifying logic, data models, file formats, UI copy, or rules, **both Mac and Windows builds must be updated and kept in sync**. Never allow the Mac and Windows applications to diverge in data representation, markdown structure, templates, or behavior.

### Change propagation workflow:
1. **Shared Logic & Models:** Edit `core/src/` (items, vault, comment templates, summary, rules, picture style/render, updater, words).
2. **C FFI Interface (if ABI changes):** Update `bindings/ffi/src/` and C header files in `Sources/CAnnoteCore/include/annote_*.h`.
3. **Rebuild Mac Static Library:** Run `scripts/build-core.sh` to update `bindings/swift/lib/libannote_core.a`.
4. **Swift Bindings & App:** Update Swift bridge adapters in `Sources/AnnoteCore/` and Mac UI in `Sources/AnnoteApp/`.
5. **Windows Tauri Backend & UI:** Update the Windows state machine in `windows/src-tauri/src/app/` and React UI in `windows/ui/`.
6. **Golden Parity Fixtures:** When format or output rules change, regenerate fixtures with `scripts/fixtures.sh` and verify with `scripts/fixtures.sh --check`.

## Stack

**Shared Core:**
- Rust 2021 edition (`core/`, `bindings/ffi/`).
- External runtime crates strictly limited to owner-approved list (`unicode-segmentation`, `image` with default features off).

**Mac:**
- Swift 6 + SwiftUI, AppKit for the non-activating panel. Minimum macOS 14.
- C interop via `Sources/CAnnoteCore/` bridging to `libannote_core.a`.
- SwiftPM package (`Package.swift`).

**Windows:**
- Tauri 2 (`windows/src-tauri/`), Rust 2021 edition.
- React 18 + TypeScript + Vite (`windows/ui/`), WebView2.
- Windows API interop via `windows` crate (windows-rs). Minimum Windows 10.

## Layout

```
core/                   Shared Rust domain core (items, vault, templates, summary, picture, rules, words)
core/fixtures/          Golden input/output fixtures for Mac/Windows cross-language parity
bindings/ffi/           Rust crate exporting C FFI functions (annote-ffi -> libannote_core.a)
bindings/swift/lib/     Universal macOS static library (aarch64 + x86_64 libannote_core.a)
Sources/CAnnoteCore/    C headers and module shim for SwiftPM
Sources/AnnoteCore/     Swift pure logic and Rust FFI bridge adapters
Sources/AnnoteApp/      Mac native SwiftUI + AppKit application (island, library, capture, settings)
Sources/Annote/         Mac application entry point
Sources/AnnoteChecks/   Mac check suite and visual regression screenshot renderer
windows/src-tauri/      Windows Tauri 2 backend (window management, hotkeys, capture, tray, system interop)
windows/ui/             Windows React 18 UI (island, note card, panel, library, settings, first-run)
scripts/                Build, check, fixture generation, packaging, and release automation scripts
wireframes/             Clickable prototype wireframe (index.html)
```

## Data format *(planned)*

Vault: `~/Annote/<project>/`

- `items/<timestamp>-<slug>.md`: frontmatter `id, kind, title, created, note, props, image`, plus `starred` when true (version 2) and `edited` when the picture was styled and saved into the note (version 3, owner 2026-12-15); body unused. `images/<id>.png` is the picture as it was saved and is never changed. A styled one is `images/<id>-edit-<8 hex>.png`. Pages, cards, thumbnails and Copy image show it. The editor, Copy's `Image:` path and Hand off use the saved one.
- `props` holds only what the Copy templates need: `link, file, page, size` (Frame); `repo, branch, files` (Build); `site, quote` (Text); `app, window, size, dropped` (Image).
- `DECISIONS.md` at the project's root: the whole log as one file for an agent, written by the app and never read back (owner, 2026-12-17, PRD 5.26). A copy, so the format needs no version.
- `images/<id>.png`, `summaries/<YYYY-Www>.md`, `project.json`. Backgrounds a person added to the picture editor live outside any project, in `<save folder>/Custom backgrounds/bg-<8 hex>.png`.
- Kinds: `Frame | Text | Build | Image | Note`. Stacks, URLs and video are later.
- Changing the format requires a version field and a migration.

## Platform notes

- **Notch and island:** two presentations, one panel. Choose per display from `NSScreen.safeAreaInsets.top > 0`, allow a manual override, re-evaluate on `NSApplication.didChangeScreenParameters`. Notch width comes from `auxiliaryTopLeftArea/RightArea`. **Unverified on this machine's display.** Test on a notched and a non-notched display first.
- **Typing focus:** whether a non-activating `NSPanel` can take the keyboard on save and give it back cleanly is **unproven**. Prototype it first (M0/M2). If it can't, fall back to "click the card to type".
- **Permissions:** Screen Recording (ScreenCaptureKit), Accessibility (highlighted text), Automation (browser URL). Request at first use with a one-line reason. The exception is the first-run window, which has one step for Screen Recording and Dictation (Speech Recognition and Microphone), each asked when the person presses its Allow (owner, 2026-12-10, extended 2026-12-12), so the first save works. Never before a press. Screen Recording is asked once per version of the app: after that a save with no grant shows the island error and never prompts again by itself. The error's button, and the Settings row's while access is off, is "Reset and allow" (owner, 2026-12-12): it runs `tccutil reset ScreenCapture` on this app's own bundle id, then asks, because an update leaves a stale entry that says off and the only other fix was to remove and re-add the app in System Settings. No permission is asked for video: there is no video recording in this version. The picture editor has two saves (owner, 2026-12-15): Save puts the styled picture in the note, inside the save folder, and Save to Downloads writes a new file to Downloads (owner, 2026-12-12), which has its own usage string. Grants are tied to the code signature, so builds need a stable identity: `scripts/bundle.sh` signs with the Apple Development identity in the keychain, whose designated requirement is the same for every build (measured 2026-12-12). A release is ad hoc unless `SIGN_IDENTITY` is set, because a certificate's email and name are readable by anyone who downloads the app. At the time of writing the dev machine has **no signing identity** and `xcode-select` points at Command Line Tools, so `xcodebuild` doesn't run yet.
- **Figma:** REST only (token in Keychain). Plugins only get events while running, so they can't save silently in the background. Poll `/v1/files/:key/meta` (`last_touched_at`), render via `/v1/images/:key` (URLs expire after 30 days). Respect rate limits and back off on 429. REST can't render motion frames, so video is out of v1. Frame size, file and page for the Copy comment are assumed to come from the same file API: confirm the fields.
- **Claude Code transcripts:** JSONL in `~/.claude/projects/<encoded-cwd>/` with `cwd`, `gitBranch`, `sessionId`, `timestamp`. Match `cwd` to mapped repos. Treat the schema as unstable and parse defensively. Repo, branch and changed files for a Build come from here and from git.

## Signing and license

- **License: MIT.** `LICENSE` is at the repo root. The copyright line says "Kyle Tran" (owner, 2026-12-09). Any dependency added later must use a permissive license that works with MIT.

**Mac signing:**
- **Signing: free.** Use an Apple Account with Xcode's "Personal Team" (an Apple Development certificate). There is no paid Developer Program membership, so there is no Developer ID certificate and no notarization.
- **What that means:** builds run on the developer's own Mac. Apple's membership page says a free account can't distribute apps. Other people build from source with their own free account, or open an unsigned build after approving it in System Settings. Don't promise a one-click download.
- **Likely paid-only:** iCloud sync, which the iPhone companion would need. Not verified. Check before planning it.
- **Unverified, check at M0:** that a Personal Team certificate keeps the Screen Recording and Accessibility grants across rebuilds, and whether the 7-day profile expiry applies to a Mac app that needs no special entitlements.
- If the app is ever shipped to other people, the path is the $99 per year Apple Developer Program, then Developer ID and notarization, distributed outside the Mac App Store. The App Store sandbox would likely block Accessibility and reading `~/.claude`. That is general knowledge, not checked.

**Windows signing:**
- No Windows code-signing certificate exists. Builds are unsigned.
- Unsigned executables and installers trigger a Windows SmartScreen warning on first run ("Windows protected your PC"). The user must click "More info" then "Run anyway". Do not promise a one-click install experience.
- Self-signed certificates are not better: they produce the same warning and add setup friction.
- The path to removing the warning is an EV (Extended Validation) code-signing certificate from a trusted CA. That requires a paid membership and identity verification. It is out of scope for now.
- Document the SmartScreen situation clearly in release notes and in `DEVELOPING.md`. Do not hide it.

## Testing & Verification Checks

Every change must be validated using the appropriate automated check commands before declaring work complete.

### Mandatory Verification Commands:

1. **Rust Core & Windows Workspace Tests:**
   ```bash
   export PATH="$HOME/.cargo/bin:$PATH"
   cargo test --workspace
   ```
   Runs all unit and integration tests across `core/`, `bindings/ffi/`, and `windows/src-tauri/`.

2. **Mac Swift Checks:**
   ```bash
   export PATH="$HOME/.cargo/bin:$PATH"
   scripts/check.sh
   ```
   Builds the universal Rust static library via `scripts/build-core.sh`, compiles the `AnnoteChecks` executable, and runs all Mac checks.

3. **Cross-Platform Parity Fixture Check:**
   ```bash
   export PATH="$HOME/.cargo/bin:$PATH"
   scripts/fixtures.sh --check
   ```
   Ensures that Swift and Rust core produce bit-for-bit identical outputs for item serialization, comment templates, summary rollups, and word budgets.

4. **Windows React UI Tests:**
   ```bash
   npm test --prefix windows/ui
   ```
   Executes headless Chrome verification for the Windows UI (island views, note card keys, panel interactions, library, and settings).

5. **Rust Lint & Clippy:**
   ```bash
   export PATH="$HOME/.cargo/bin:$PATH"
   cargo clippy --workspace --all-targets -- -D warnings
   ```

6. **Fast Mac Local Build:**
   ```bash
   export PATH="$HOME/.cargo/bin:$PATH"
   scripts/bundle.sh
   ```
   Verifies that the Mac app bundle (`build/Annote.app`) compiles and links cleanly.

## Working agreements for agents

- **Dual-platform synchronization:** Whenever changing domain models, item storage, frontmatter, copy templates, summary calculations, note rules, or picture styling, update both the shared Rust core (`core/`), the Mac Swift code (`Sources/`), and the Windows Tauri/React code (`windows/`). Do not leave one platform behind.
- **Run verification checks:** Always run `cargo test --workspace`, `scripts/check.sh`, `scripts/fixtures.sh --check`, and `npm test --prefix windows/ui` when making changes that touch shared logic, bindings, or UI.
- Make the smallest change that satisfies the task. Don't add settings, sources or kinds without a stated user need.
- **Version rule** (owner, 2026-12-17). The repo-root `VERSION` file is the single source of truth for both platforms. Each release is the last one with its third number plus one: 1.3.0, then 1.3.1, then 1.3.2, and from 1.2.x it is 1.2.(x+1). Always three numbers. Never bump the first or second number on your own: only the owner picks that. `scripts/check-version.sh` enforces it, and `package.sh` and `release.sh` both run it.
- **Two Mac builds.** `scripts/bundle.sh` is the fast local build (debug with `-O`, in `.build-fast`) and carries developer-only code, so it is never shipped. `scripts/package.sh` builds the real release. Do not set `RELEASE=1` for a test build, and do not copy `build/Annote.app` into a release.
- The Summary cites item numbers (#112). Never invent a decision the user didn't record.
- Keep the UI copy inside the word budgets. Run the checks before saying a copy change is done.
- State what you verified and what you didn't. If a platform API behavior is assumed, say so in a code comment or PR.
- Out of scope for v1: motion-frame video, iPhone companion, MCP server, case-study assembly, sending to an agent from the app. Don't start them unprompted.
