# Handover: Annote

Written 2026-12-08. Read `AGENTS.md` first. It is the source of truth for the product rules. This file covers state, blockers and what to do next.

## What this is

A small macOS app that lives in the notch (or as a floating pill on screens without one). The hotkey saves what you are looking at, then opens a note field already focused. Items roll up into a weekly Summary. The only agent feature is Copy: a short comment built from where an item lives and what it is.

## State right now

Updated 2026-12-08, after the first build was tried. The earlier version of this file said no Swift code existed. That was wrong by then.

| Thing | State |
|---|---|
| App | Builds with SwiftPM (`swift build`). About 8,500 lines in `Sources/`. Menu bar app. Dock icon only while the Library window is open (Settings, Show in Dock) |
| Checks | `scripts/check.sh`. 1541 pass. Plain executable, because XCTest needs the Xcode license |
| App bundle | `scripts/bundle.sh` writes `build/Annote.app`, signed ad hoc. The version is the `VERSION` file |
| Packaging | `scripts/package.sh` writes `dist/Annote-<version>.dmg`, `.zip` and `.sha256`. `scripts/release.sh "note"` pushes and makes the GitHub release. Not notarized |
| About and updates | Settings, About: version, developer (Kyle Tran, 2026), Check for updates. No license or source rows (owner, 2026-12-09); the MIT `LICENSE` file stays in the repo. Reads `api.github.com/repos/kyle-tran-quang/annote/releases/latest` on a button press only. Opens the release page, never installs. **Unverified:** the answer for a real release, because none existed when it was built |
| Island | Notch or pill. Hotkey saves, note card, panel (Timeline, Summary), "Open Annote" button in the panel |
| Library window | Sidebar (folds away), All projects grid, project timeline with zoom, Themes, Hand off, Settings as a sidebar page |
| Settings | A page of the Library window, not its own window. Includes Open at login. Seven rows get a small demo at the right (PRD 5.22, decided 2026-12-09, in progress: see `Sources/AnnoteApp/Settings/Demos/`) |
| Looking at the UI | `AnnoteChecks --shots <folder>` draws the Library and Settings to PNG. `Annote --render-previews <folder>` draws the island. This shell cannot take screenshots |
| Git | Remote `kyle-tran-quang/annote` on github.com |
| Signing identities | 0. `xcode-select` points at Command Line Tools |

## Decided

- Name: Annote. Not checked for clashes with an existing app or trademark.
- Notch on notched Macs, floating pill elsewhere, same content.
- Hotkey saves first, then a focused note field. Return saves, ⌘Return saves and copies, Esc skips.
- Click the notch or island opens the panel: Timeline, Summary.
- Copy is the only agent interaction. Templated text, no model.
- Hot corner is off by default. The selectable corners come from the macOS settings. If macOS takes the corner, ours turns off and says so.
- Minimal copy with word budgets. No decorative symbols, no filler.
- Figma through the REST API, not a plugin. Local-first. Plain files on disk.
- Free signing (Personal Team), MIT license. No distribution to other people.
- Out of scope for v1: motion-frame video, iPhone companion, MCP server, case-study assembly, sending to an agent from the app.

## Open

1. ~~Inbox~~ **Cut** (owner, 2026-12-09). The wireframe still has one. Ignore it.
2. ~~Reminder~~ **Kept, built, off by default.** Settings, Reminder: Off, 30 minutes, 1 hour, 2 hours. See `Reminder.swift`. No Snooze. Dismiss means not again today. It only counts a gap inside one day, on weekdays 09:00 to 18:00. Unverified: how it looks and feels in the real island, and whether it forms a habit (needs a week of real use).
3. **Chat apps can't open an image path.** Copy gives a path. Decide whether Copy should also put the image on the clipboard.
4. **Quote injection:** highlighted web text goes into the comment on a labelled line. No warning line, by choice. Revisit if it matters.
5. **Hotkey conflicts:** `⌃⌥Space` is not checked against other apps.

## Unproven (the code builds and the checks pass, but a person has not driven these)

- A non-activating `NSPanel` can take the keyboard on save and give it back cleanly. This decides the whole save flow.
- Notch geometry from `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea/RightArea` on this display.
- A global `NSEvent` mouse-moved monitor detects the corner without extra permission, including over full-screen apps and on every display.
- Hot-corner values: 14 = Quick Note is from memory. Which values mean free is assumed. Whether a corner with a modifier counts as taken is assumed. How the app learns the user changed the setting is undecided.
- A free Personal Team certificate keeps Screen Recording and Accessibility grants across rebuilds. Whether the 7-day profile expiry applies to a Mac app like this.
- Figma API fields for frame size, file and page.
- Claude Code transcript fields (`cwd`, `gitBranch`, `sessionId`, `timestamp`): key names were checked once, content was not read. The schema may change.

## Your steps first (these need you)

1. `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
2. Open Xcode, sign in with your Apple Account (Settings, Accounts). That creates the free Apple Development certificate.
3. Run `xcodebuild -version` and `security find-identity -v -p codesigning`. You want a version number and one identity.
4. Optional: `brew install xcodegen`. `AGENTS.md` assumes it. If you'd rather not, a plain Xcode project works, and `AGENTS.md` should change to match.

## Next, in order

1. **Spike, one file, throwaway (1 session).** A tiny AppKit app that proves the unknowns before any structure:
   - Borderless non-activating panel at the notch, sized from the real geometry. Print the numbers.
   - Global hotkey with Carbon `RegisterEventHotKey`. On press: panel opens, text field focused. Type in it, press Return, and confirm the keyboard returns to the app you were in (test with TextEdit, mid-sentence).
   - A global mouse-moved monitor logging when the pointer rests in a corner. Read `defaults read com.apple.dock wvous-bl-corner` and friends.
   - **Done when:** you can type a note without the previous app losing its caret, or you know it can't and the fallback ("click the card to type") is chosen.
2. **Decide from the spike.** Update `AGENTS.md` where an assumption turned out wrong. Settle open items 1 and 2.
3. **Project setup.** `git init`, move the test script into the repo, create the project (XcodeGen or plain), add `.gitignore`.
4. **Core.** Item model and file I/O, note card, panel with Timeline, Copy templates (port the wireframe's `comment()`), unit tests for the templates and the length caps.
5. **Sources.** Hotkey save by app: highlighted text, screenshot, Figma link. Then Claude Code transcripts for Build items. (Figma polling and the Inbox are cut, owner 2026-12-09.)
6. **Hot corner and Summary.** Then re-test on a second display or with the notch override.

## How to re-check the wireframe

Open `wireframes/index.html` in a browser. To run the checks, use Node 24 and Chrome:

```
node /tmp/tl-test/test3.mjs "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "file:///Users/kyletran/Documents/annote/wireframes/index.html"
```

The script is not in the repo. If `/tmp/tl-test` is gone, the checks need rewriting. `AGENTS.md` lists what they covered.

## Stale

`~/.claude/plans/i-want-to-build-snuggly-beacon.md` describes the earlier, larger design (handoff folder, write-back, tags, dedupe, digest). Don't follow it. `AGENTS.md` and the wireframe are current.

## Prompt for the next chat

> Read `HANDOVER.md` and `AGENTS.md` in /Users/kyletran/Documents/annote. I've done the setup steps under "Your steps first" (or tell me which I haven't). Start with step 1, the spike. Build only what the spike needs and tell me what you verified and what you didn't.
