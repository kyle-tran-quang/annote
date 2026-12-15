# Handover: Annote

Written 2026-12-08, updated 2026-12-12. Read `AGENTS.md` first. It is the source of truth for the product rules. This file covers state, blockers and what to do next.

## What this is

A small macOS app that lives in the notch (or as a floating pill on screens without one). The hotkey saves what you are looking at, then opens a note field already focused. Items roll up into a weekly Summary. The only agent feature is Copy: a short comment built from where an item lives and what it is.

## State right now

Updated 2026-12-08, after the first build was tried. The earlier version of this file said no Swift code existed. That was wrong by then.

| Thing | State |
|---|---|
| App | Builds with SwiftPM (`swift build`). About 8,500 lines in `Sources/`. Menu bar app. Dock icon only while the Library window is open (Settings, Show in Dock) |
| Checks | `scripts/check.sh`. 2688 pass, 0 fail (2026-12-15). `AnnoteChecks --only-tap` runs the double tap, pill and permission checks in a few seconds. `--only-editor` runs the picture editor, backdrop and item page checks (303). `--time-editor` prints how long the editor's drawing takes (release build). Plain executable, because XCTest needs the Xcode license |
| App bundle | `scripts/bundle.sh` writes `build/Annote.app`, signed ad hoc. The version is the `VERSION` file |
| Packaging | `scripts/package.sh` writes `dist/Annote-<version>.dmg`, `.zip` and `.sha256`. `scripts/release.sh "note"` pushes and makes the GitHub release. Not notarized |
| About and updates | Settings, About: version, developer (Kyle Tran, 2026), Check for updates. No license or source rows (owner, 2026-12-09); the MIT `LICENSE` file stays in the repo. Reads `api.github.com/repos/kyle-tran-quang/annote/releases/latest` on a button press only. Update and Restart install a newer release from inside the app (`UpdateInstall.swift`, PRD 5.25, built 2026-12-12): size and SHA-256 against GitHub's digest, then bundle id, version, signature and quarantine, then a shell script swaps the app after it quits. Copies that cannot replace themselves keep Download. **Verified 2026-12-12:** the real endpoint answers 200 for v1.1.1 and the code's own result is right for older, equal and newer versions. The download, hash, unpack and verify steps ran against the real v1.2.0, and the swap script ran with real processes and a stand-in opener. **Unverified:** the Update and Restart buttons in a running app, the real relaunch after a swap, and the first real update (builds before this one have no button, so it needs a release newer than the one installed) |
| Island | Notch or pill. Hotkey saves, note card, panel (Timeline, Summary), "Open Annote" button in the panel |
| Library window | Sidebar (folds away), All projects grid, project timeline with zoom, Themes, Hand off, Settings as a sidebar page |
| Settings | A page of the Library window, not its own window. Includes Open at login. Eight rows get a small demo at the right (PRD 5.22, decided 2026-12-09, in progress: see `Sources/AnnoteApp/Settings/Demos/`) |
| Looking at the UI | `AnnoteChecks --shots <folder>` draws the Library and Settings to PNG. `Annote --render-previews <folder>` draws the island. This shell cannot take screenshots |
| Git | Remote `kyle-tran-quang/annote` on github.com |
| Signing identities | 1 (Apple Development, valid to 2027-12-08). `bundle.sh` uses it. `package.sh` stays ad hoc. `xcode-select` points at Xcode |

## Changed 2026-12-15 (picture editor second pass, quiet facts column)

From one owner message with a screenshot of the item page. Built and checked. **Not driven by a person.** PRD 5.24 and 7 have the detail.

1. **Facts column.** Label and value are one size (13 pt page, 12 pt side pane) under the 17 pt note. App and Size are no longer rows. Window stays (up to three lines). Copy still carries both.
2. **Two saves.** Black **Save** puts the styled picture in the note and closes the editor. **Save to Downloads** is unchanged. The saved picture is never overwritten: the styled one is `images/<id>-edit-<hex>.png`, named by a new item key `edited`, and an item file that carries it is **version 3** (same idea as `starred` and version 2). A small icon, Use original picture, takes it back out.
3. **Custom backgrounds.** A dashed plus tile adds an image (copied, converted to PNG, long side held to 3000 px). Added ones show after it. Hover cross or right-click Remove sends one to the Trash. Files are in `<save folder>/Custom backgrounds/`.
4. **Palette.** Old set (Blush, Slate, Dusk, Cobalt, Aurora, Ember, Ink) replaced by eleven muted tinted surfaces (Mist, Paper, Sand, Clay, Sage, Fog, Graphite, Midnight, Forest, Umber, Black), no stop above OKLCH chroma 0.075, with grain and a shadow tinted from the backdrop's own hue. Old names in a kept look map to the nearest new one.
5. **Found and fixed on the way** (each has a check that fails without the fix, shown by breaking the code on purpose): a project's chosen thumbnail would have drawn the original while the picker drew the styled picture (now both draw the styled one); a failed Save would have blamed the Downloads folder (it has its own message now); a late Save could close a different editor opened in the meantime; one old check hard-coded "version 3 is above this build" and is now written from `ItemFile.newest`; one Copy image check asserted only that the call returned true (now it compares the clipboard bytes).

**Follow-up the same day (owner: Save buttons differ in size, make Save to Downloads a dropdown, editor is laggy).**
- Save is a black button and the chevron beside it is its own black rounded button (56 x 46 pt, hover lightens it, as Save does). Save to Downloads is in its menu, and "Saved to Downloads" shows under the buttons for two seconds. The first chevron was an 11 pt target because a `Menu` in `.borderlessButton` style ignores its label's frame. **Unproven, needs your mouse:** that the whole new shape takes the click, the hover, and the real menu (an offscreen render cannot draw a `Menu`, so the shots use a stand-in chevron, as the note card does).
- **Lag, measured before fixed.** Cause was not slow drawing: a 1.5 s drag put 0 pictures on screen, because a finished picture was dropped if a newer value had arrived. Now 76, and drafts (half size, about 9 ms) are drawn while a drag is going. Details and numbers are in PRD 5.24 under Speed. **Not changed:** the shadow, about 17 of the 38 ms of a sharp picture. **Unproven:** how it feels in the real window.

**What was NOT done.** I was asked to look at premium gradients online, in mockup and showcase tools. **I could not**: web search is blocked in this environment, and a fallback hit a captcha. The palette is derived from two datasets I could fetch (uiGradients: 382 gradients, median stop chroma 0.126, 56 gradients at or under 0.085; Radix tinted neutrals, under 0.02) and judged by eye on rendered images (`AnnoteChecks --shots-backdrops <folder>` draws every backdrop on a light and a dark screenshot). It is not copied from what any mockup tool ships. If a stop looks wrong to you, it is one line in `PictureStyle.swift`.

**Unproven (needs a person):** the hover cross and right-click Remove on an added tile, the file panel behind the plus tile, the editor closing after Save in the real window, how the grain and the tinted shadow look on real screenshots at 1:1, dark mode, the Downloads prompt.

**Decisions to confirm.**
1. Copy's `Image:` line and Hand off use the **saved** picture, not the styled one, so an agent reads what was captured, not a presentation. Everything a person looks at shows the styled one.
2. Save closes the editor. Use original picture is an icon (a tooltip and a spoken name, no word), to stay inside the editor's 24 words.
3. Item file version 3: a build from before this skips such a file and never rewrites it (so it cannot drop the key), which means an old build does not list an item that was styled. Updating brings it back.
4. Custom backgrounds are one folder for all projects, in the save folder, and move with it.
5. The old preset names map to the nearest new one instead of the default.

## Changed 2026-12-12, latest (three owner bugs)

Built and checked (2473 pass). **Not driven by a person.**

1. **Pill stays with gestures off (notchless).** `hidesIdleIsland` no longer needs `notchGestures`, and `watchesReveal` (new) does. Gestures off hides the resting pill and stops watching the reveal strip. Two mutation runs broke it back and four checks went red.
2. **Screen Recording after an update.** Cause, measured: an ad hoc signature is the hash of one build, so each build or update is a new identity and the old entry says off. Fixes: (a) `bundle.sh` signs with the Apple Development identity in the keychain (two builds with different contents print the same `designated =>` line); (b) "Reset and allow" (island error, Settings row, first-run retry) runs `tccutil reset ScreenCapture <own id>` then asks. `tccutil` needs no sudo for an app's own id (run on the trial id). **Release builds are still ad hoc** (see Decisions below).
3. **Next input source.** Real conflict: macOS has `⌃⌥Space` on for the next input source (entry 61) and two keyboard sources are enabled (British, Vietnamese Telex). Fixes: a closed notice now stays closed across launches (`hotkeyNoticeClosed`, keyed by shortcut and problem); a modifier tapped twice is a shortcut (`DoubleTap.swift`, `ModifierTapWatcher.swift`, `SaveShortcutRegistrar`), recorded from Settings, Change.

4. **Open the macOS page from a blocked shortcut (owner follow-up).** A button, "Keyboard Shortcuts", in the notice window and under the Save shortcut row, only when macOS holds the shortcut (`SystemSettingsPage` in `Hotkey.swift`, `SettingsLogic.openShortcutsPane`). The link is `x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts` (`?Spotlight` for Spotlight). The pane id and section names were read from `/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex` on this Mac. **Unverified: that the link lands on the section.** `open` returned 0, but this shell has no window server session to see what opened, so System Settings was running with no window. If the section is refused the button opens the Keyboard pane. A render of the notice window caught the label cut off ("Open Keyboard Short..."), so it is now "Keyboard Shortcuts".

**Unproven (needs your keyboard):** that a double tap fires with another app in front (it reads `CGEventSource.flagsState`, probed readable but not pressed); how 50 ms sampling feels; that `Reset and allow` makes macOS show the prompt straight after the reset; that a certificate-signed build keeps a real grant across a real rebuild (identity is equal, a grant was never made and kept). Your current `build/Annote.app` has an ad hoc grant, so the first run of the newly signed build asks once.

**Decisions to confirm.**
1. Releases stay ad hoc. Signing a release with your Apple Development certificate would put its email, a user id and a name in the download. It would fix the update problem for other people. Say so if you want it.
2. A double tap needs no Control or Option and is not checked against macOS, because it ends at the second release and a key or click cancels it. macOS Dictation can be set to a double press (**unverified**).
3. I did not add an input source workaround beyond the above. If you do not use the next input source shortcut, turn it off in System Settings, Keyboard, Keyboard Shortcuts, Input Sources, and `⌃⌥Space` is free.

## Changed 2026-12-12, later (item page column and picture editor, PRD 5.24)

Built and checked, not driven by a person. The item page's right column is minimal (note, grey-label rows Date, Item, Project, source, then bare icons), and the pencil opens a picture editor: eleven backdrops plus a colour tile, Padding, Corners, Shadow, Softness, Distance, Size, and Save to Downloads as a new PNG. `PictureStyle.swift` (core, pure), `PictureRenderer.swift` (one drawing path for preview and file), `PictureEditorState.swift`, `PictureEditorView.swift`. `AnnoteChecks --only-editor` runs just those 91 checks in a few seconds. **Unproven:** slider feel, the colour panel, how the backdrops look on real screenshots, the Downloads prompt, a very large render's time and memory. **Decisions to confirm:** no MP4, GIF, timeline or crop (video is out of scope); Save writes a new file and never edits the item; the look is kept between launches.

## Changed 2026-12-12 (owner feedback, one pass)

Everything below is built and has checks, and none of it has been driven by a person. PRD sections are in brackets.

- **First run** (5.11): no name step (the default project "My project" exists), one Allow access step for Screen Recording and Dictation, example use cases are general, a closable shortcut notice window replaces the island line that vanished after 7 seconds. No video permission anywhere.
- **Note card** (5.2): Save is the prominent button with a menu (Save and copy, Copy only), Delete is red, clicking the picture copies it and the card stays, a "Saved" status, errors stay until acted on, and the placeholder is "Add a note". The panel's rows have thumbnails and a Save button on the inline note.
- **Screenshot selection** (5.3): it survives an app, desktop or display change, and Esc cancels it from anywhere (a global Esc hotkey while it is up, released the moment it ends).
- **Click away** (5.2): a click in the Library or Settings closes the card or panel and saves what was typed.
- **Notchless autohide** (5.22): on by default, shows on a 0.3 s rest at the top middle.
- **Library item page** (5.8, 5.17, 5.19): the note is the title (a multi-line text box when clicked, Return for a new line, Command Return or Save to save, type 17 pt, owner follow-up 2026-12-12), the source is read only, "Copy as prompt for agents" is an accordion, no Edit button, no Copy image button (right-click the picture), Left and Right arrows move between notes. The hover pill is Star, Rename, Copy image, Move to, Delete.
- **Themes** (5.9): grouped by fixed rules (`AnnoteCore/Themes.swift`), no model, not editable. Drawn as a free canvas. No lines at rest. Hovering an item lifts it and draws lines to the few items it shares the most words or source with (`AnnoteCore/ItemRelations.swift`), in any theme, and only closer than Big picture. Nothing fades. Lines by item kind were tried first and cut: they made no sense. layout and zoom math in `AnnoteCore/ThemeCanvas.swift` (pure, checked), state in `Library/ThemeCanvasModel.swift`, drawing in `LibraryThemesView.swift`. The zoom control drives it in Themes. Scroll and pinch come from a local event monitor in `LibraryThemesView.swift` and have never been fed a real event. `themes.json` files from the old version are orphaned and unread, and safe to delete. The local model stays for Ask only.
- **All projects** (5.8): the plus is the first tile of the grid, and the bottom right Add is not drawn there.

**Decisions to confirm.** Each was my reading of the feedback.
1. No Skip on the permissions step.
2. "Persistent" means errors stay and the card stays. The keyboard is handed back after about 8 seconds. The "Saved" status and the reminder still time out.
3. A global Esc takes the key from other apps while a screenshot selection is up. If Esc has no route, a 60 second idle limit ends the selection.
4. Only the stored-theme and suggestion code was removed. The local model stays for Ask.
5. Autohide is on by default, so people with a notchless Mac see the pill vanish after upgrading. **Changed 2026-12-12 (owner):** Notch gestures off now hides the pill too, and the reveal strip is not watched. It used to keep it drawn. The way back is the save shortcut, the hot corner or the menu bar icon. It takes the last word of the Settings budget (80 of 80).
6. Library saves go through `AppModel.setNote`, so a Library edit no longer wipes a half-typed note in the island row.
7. A screenshot taken after switching app takes its app and window from the window under the box, and drops the Figma link.

**Unproven, this pass.** The Themes canvas with a real trackpad (pinch, two-finger scroll, drag) and a drag that ends over a card. Real Speech and Microphone prompts from the first-run window. The notice window not taking focus. SwiftUI `Menu` (Save menu, project menu) and Esc in the non-activating panel. The click-away fix with real windows. Overlay persistence across a real Space switch and over full-screen apps. Plain Esc registering as a Carbon hotkey. The reveal strip and its timing on a real notchless display. Arrow keys, Return and click-away saves in a real Library window. Theme names on real notes. The New project tile, and the hover pill widths.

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
