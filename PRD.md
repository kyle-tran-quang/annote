# Annote: product requirements

Draft 2, 2026-12-08. Design phase only. No code exists and none should be written until the owner says so.

Where this file and `AGENTS.md` disagree, this file is newer and wins for the product. Section 11 lists every difference. `AGENTS.md` is updated once the owner has judged the prototypes. Where this file and the owner's own words disagree, the owner is right and this file is wrong.

Sources: three earlier chats, `AGENTS.md`, `HANDOVER.md`, the wireframe, `designs/00-decisions-and-patterns.md`, `designs/01-ux-direction.md`, `designs/02-native-component-map.md`, the six Margin screenshots in `designs/references/`, and the owner's micro-feature list of 2026-12-08.

## How to read the labels

| Label | Meaning |
|---|---|
| **Decided** | The owner said it. |
| **Assumed** | An inference. Cheap to flip. The design works either way. |
| **Open** | The owner has to decide. A recommendation is given. |
| **Unverified** | A macOS or Figma behaviour nobody has run. |

## 1. Summary

Annote is a native macOS app that lives in the notch (a floating pill on Macs without one). One gesture saves what you are looking at. A note field opens at once, with the placeholder "Add a note". Saved items roll up into a weekly Summary and a visual Library. In the Library the user can ask about a project, group items into Themes, add images, and put items in an order to shape a story. On a card the user can add, rename, star, copy the image or delete. Each project has a settings page. One agent feature, Copy, turns any item into a short comment you paste into a coding agent or chat.

Annote is a separate app from Margin, the owner's earlier app. **Decided**: "It's Annote - a separate app."

## 2. Problem and users

**Users** (known): designers who want to tell honest stories about their work (weekly updates, case studies, meeting decks, moodboards) without breaking flow.

**Problem** (known): the work scatters across Figma, chats, notes and code builds. It then has to be rebuilt from memory. Collecting screenshots is not the hard part. Synthesis is.

**New use case** (decided, 2026-12-08): give a coding agent the context of a Figma frame, with the designer's reason, using the Figma MCP. The user's side must be simple. The app side can be complicated.

No user research exists. None is invented here.

## 3. Principles, in priority order (carried from `AGENTS.md`)

1. **Effortless.** Saving takes under 2 seconds and one gesture. The item is saved the instant the save completes. The note is optional.
2. **Minimal.** The fewest words and controls that work. Word budgets per state (section 9).
3. **Simple.** If a feature needs a settings pane to be understood, cut it or default it.
4. **The unit is a decision.** An item is something saved plus one line on why.
5. **Agents need context, not a workflow.** Copy is the only agent interaction.

## 4. Scope

| In this release | Later phase | Out |
|---|---|---|
| Hotkey, click and hot corner saves | **Video (Record).** Decided: "Video can be in a separate phase." | Sending to an agent from the app |
| Screenshot with area selection | iPhone companion | MCP server built by Annote |
| Note card with "Add a note", project menu, voice dictation | Case-study assembly | Shipping or downloading a model. Network calls by Annote (except Figma, see 5.4) |
| Item kinds: Frame, Text, Build, Image, Note | | |
| Copy, per kind. In the Library: copy image, star, delete (**assumed**, 5.17) | | |
| Panel: Timeline, Summary | | |
| Library window: projects, Ask, detail | | |
| Project info, editable notes, add images, hover Add and Rename (**assumed**, 5.6, 5.14 and 5.16) | | |
| Project settings page, delete project (**assumed**, open #30 to #32, 5.18) | | |
| Themes, by hand, with suggestions from a local model if there is one (**assumed**) | | |
| Arrange, a custom order (**open**, 5.13) | | |
| Hand off (**assumed**, section 5.10) | | |
| Menu bar menu, Settings (save folder, local model, agent setup), first run | | |
| Reminder, off by default, set in Settings (**decided**, owner 2026-12-09; the rules are **assumed**, see 5.20) | | |

## 5. Features

### 5.1 Three triggers, one destination
Hotkey (default `⌃⌥Space`, rebindable), a click on the notch or island, and one hot corner. No fourth trigger. The Library and Settings have no note field, because that would be a fourth. Ask has a question field, which saves nothing. The Library can make an item by hand (a Note or an Image, 5.14 and 5.16) and can start the same screenshot into the project on screen (5.16). That is a save from a window the user opened, not a trigger. **Assumed.** The three triggers are **Decided** (`AGENTS.md`).

Hot corner is off by default. The selectable corners come from macOS (`defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner`). If macOS takes the corner later, Annote's corner turns off and says so in the island.

### 5.2 Note card
Opens after every save from a trigger, with the field focused. A save started in the Library opens the item's detail instead (5.16). The wording and layout follow the owner's Margin reference.
- Header: "Saved to {project}" with the project as a native macOS menu. Picking another project moves this item **and makes that project the active one**, so the next save goes there too (owner feedback, 2026-12-08). The Library opens on the active project, and shows a newer choice the next time it comes forward. **Assumed.**
- One key hint at a time: "esc to dismiss" while empty, "return to save" while typing. **Decided** (reference).
- Placeholder: "Add a note". **Decided** (owner, 2026-12-12). It replaced "Why this?", which asked for the reason but read as a question to answer. The product thesis is unchanged: the note is still the why.
- Keys: `Return` saves the note and the island says "Saved" for a moment. `⌘Return` saves and copies. `Esc` keeps the item and drops the text. Clicking back into your app saves what is typed.
- **Buttons** (owner, 2026-12-12: "Copy" and "Undo" were unclear, and Save should be the prominent one). Save is the prominent button at the bottom right, with a pull-down: Save and copy, or Copy only. Copy only copies the comment as it would read with the typed note and changes nothing else: nothing is saved, the card stays, and the header says "Copied" for a moment. Delete is red, at the bottom left, and removes the item this card saved (to the Trash, so the Library's Undo bar brings it back for 6 seconds). All are buttons, never keys. **Unverified:** that a SwiftUI `Menu` opens and takes Esc correctly inside the non-activating panel.
- **The picture.** Clicking it puts the image on the clipboard (a write, never a read) and the card stays open. The header says "Image copied" for a moment. A card with no picture on disk does nothing. It does not take the keyboard.
- **The card stays** until the person acts on it (owner, 2026-12-12: "island action needs to be persistent, remove the set interval"). An empty card with the pointer away hands the keyboard back after about 8 seconds and says "Click the note to type.", but never closes by itself. Errors stay until dismissed or acted on. Only the "Saved" status (a few seconds) and the inactivity reminder time out.
- **Clicking away.** A click in another Annote window (the Library, Settings), or one of those windows taking the keyboard, counts as clicking away for the card and the panel: the typed note is saved and the island closes, the same as a click in the person's own app. Before this, the island stayed open over the Library and Esc did nothing, because a global monitor never sees clicks sent to Annote's own windows (owner, 2026-12-12). The island itself, the selection overlays and pop-up menus do not count. **Unverified** with real windows.
- Preview of what was saved: the image for Frame and Image items, the quote for Text, the changed files for Build. A Note has none. **Assumed.**
- Theme: always dark, like the island. **Decided** (notch and island always dark). The owner said the white reference is only a reference. Whether the card should follow the macOS theme was not said. **Assumed**: dark. A review-only light version exists in the prototype.

### 5.3 Screenshot
The fallback when the frontmost app has nothing better to save.
1. The hotkey starts an area selection, and so does Add, then Screenshot, in the Library (5.16). The island says: "Drag an area or click a window." (from the Margin capture banner)
2. There are two ways to choose, in the same selection. **Decided** (owner, 2026-12-08).
   - **Snap to a window.** Move the pointer over a window and it is outlined. One click saves that whole window.
   - **Drag an area.** Press and drag to draw your own box. The box ignores window edges. Release to save it.
   - A press that moves is a drag. A press that does not move saves the outlined window. **Assumed.**
   - Annote's own island and note card cannot be chosen. **Assumed.**
3. The item is written on the click, or when the drag ends. Then the note card opens. Esc saves nothing. A click with no window under it, such as the desktop, saves nothing. **Assumed.**
4. This changes "the item is saved the instant it's triggered". The item cannot exist before the area is chosen. **Assumed.**
5. The Image comment needs `{app}` and `{window}` (section 6). A window save takes both from the window clicked. A drag takes both from the frontmost window when the hotkey was pressed. **Assumed.**
6. Needs Screen Recording permission, asked in first run (5.11), once per version of the app, with one line of reason. A save with no grant shows the island error with Open System Settings and does not ask again. Finding the window under the pointer needs the same permission.
7. **The selection stays until the person ends it** (owner, 2026-12-12). Switching app (Command Tab, the Dock, Mission Control) or desktop (a Space) does not cancel it, a display change rebuilds the overlays instead of cancelling, and time does not end it. It ends on a click or drag, or on Esc. The island line stays up the whole time. The overlays join every Space and sit over full-screen apps.
   - **Esc cancels it from anywhere.** While the selection is up Esc is a global key (the same Carbon route as the save hotkey, no permission), so it still works after the person switched and the overlay is no longer the key window. It is released the moment the selection ends, so it never reaches the note card or another app afterwards. While the selection is up, an Esc pressed in another app cancels the selection and that app does not see it.
   - Safety net: if Esc could not be registered and no overlay has the keyboard, the selection ends after 60 s with no pointer input.
   - A screenshot chosen after the person switched takes its app and window from the window under the box, and carries no Figma link read at the hotkey.
   - Owner check (`ANNOTE_SELECTION_FACTS=1` prints counts, no titles or pixels): that the overlay stays on screen across a Space switch and over a full-screen app, and that plain Esc registers.
8. **Unverified:** that Annote can find and outline the window under the pointer over other apps, including full-screen apps and every display (section 12).

### 5.4 Figma frame to a coding agent
**The flow (decided):**
1. In Figma, the user selects a frame and copies its link (Figma's own copy and paste).
2. The user presses the hotkey. Annote takes a screenshot of the frame and attaches the link from the clipboard.
3. The note card opens. The user types why and presses Return, or `⌘Return` to save and copy.
4. The user pastes into the coding agent. The comment holds the link, the image path, the user's note, and one fixed line telling the agent to read the frame with the Figma MCP.

**Decided from the owner's answers:**
- Annote does **not** send keystrokes to Figma. Selecting and copying is "more convenient" for the user. No Accessibility permission is needed for this.
- "It only records a screenshot at this point. If anything more complicated it's gonna need Figma MCP." Annote's job is the pointer, the picture and the why. Reading the frame's structure, size or page is the MCP's job, not Annote's.
- The comment carries the user's note **and** a fixed line. Proposed wording: `Read this frame with the Figma MCP.` **Assumed.** It is the last line, only on Frame items.

**How Annote decides it is a Frame:** the frontmost app is Figma and the clipboard holds a Figma link with `node-id`. The clipboard is read once, only in response to the hotkey. Otherwise the save is an Image (a screenshot of Figma), with no fixed line. **Assumed.**

**Risk, assumed and unsolved:** the clipboard may hold an old link, because Annote may not poll the clipboard and cannot know its age. The wrong link would be attached to the right picture. Proposed: the note card shows the attached file name, so a stale link is visible, and a way to remove it. Not designed yet. **Open.**

**Open: does v1 keep the Figma REST API and token?** `AGENTS.md` uses REST for frame name, size, page, and polling. The owner's "only records a screenshot" points to dropping it. **Recommended: drop it from this release.** The agent reads name, size and page from the link through the MCP, so Annote does not duplicate that. This removes the token step (the roughest step for a new user), the Keychain item, rate-limit handling, and the "Add token" error. Consequence: the Frame comment loses its size and page lines, and the Inbox loses Figma polling as a source. If the owner wants to keep REST, say so.

**Known limit:** Annote cannot check that the agent has the Figma MCP. The comment must still make sense as plain text.

### 5.5 Voice dictation
A microphone button beside the note field. **Decided**: "Yes, that will be nice." Needs Microphone and Speech Recognition permission, asked at first use. Recognition has to run on the device, because the app makes no network calls. **Unverified**: that on-device recognition works on the owner's macOS version and language. Design the permission request and the denied state.

**Also in the Library** (owner, 2026-12-09): the note on an item page (it reads "Add a note" when empty, 2026-12-12) has the same microphone, beside Save. It is the same on-device recognizer, with the same words: Dictate, Stop dictating, Microphone is off. Spoken words go after what is typed, never over it. Save, Esc, opening another item, an arrow key to the next item and closing the window all stop it and keep what was heard. The Add button's one-line field and the About field have none (not asked for). **Unverified:** a person has not driven it, and no microphone permission can be granted from the build shell, so the checks use a fake recognizer.

### 5.6 Projects
- One project is active until switched. The hotkey saves into it. It never guesses from the frontmost app. **Decided.**
- The switcher sits in the panel title. A project can also be chosen in the Library sidebar, which does not make it active. **Assumed.**
- First run creates "My project" and makes it active. Rename, the About text and delete are on the project settings page (5.18), not in Settings. Each project has an About text (5.14). **Assumed.**
- Item numbers (`#112`) are unique across projects, so a number names one item everywhere. **Assumed.** This touches the data format.

### 5.7 Panel (opens from the island)
Tabs: Timeline, Summary. The note field is at the top, focused.
- Timeline: this week of the active project, text-first. **Assumed.**
- Summary: Shipped, Decided, No note, each line citing item numbers. Never invents a decision. Copy only, for the week shown. Past weeks by stepping back. **Decided** (`AGENTS.md`).
- **Opening an item** (owner, 2026-12-10: "when I try to click an existing note, I want it to open the corresponding note in the window. I missed that out."). A click on a Timeline row, a Summary line or a number in the "No note" line closes the panel and opens that item's page in the Library window, like Open Annote does. The window leaves Settings or the project's settings if it was there, and moves to the item's project if it was looking at another. Copy and Add note on a row do not open it. The hover shows a faint well, no words, and VoiceOver says "Opens in Annote". A half-typed note on a row is kept when the panel closes this way (it was dropped before, which also lost it on a click away). **Unverified:** a person has not clicked a row in the real island, including that the first click lands while the panel is not the key window.
- **Microphone in the panel** (owner, 2026-12-10). The top note field and the inline field on a row that has no note both have the microphone from 5.5, on the same on-device recognizer, with the same words. One microphone at a time. Spoken words go after what is typed. Return, a click on another row's microphone, the Summary tab, Esc, Close, a click away, the save shortcut and opening the Library all stop it. Words dictated into a field that is then saved or cleared are never written back. **Unverified:** a person has not driven it, and no microphone permission can be granted from the build shell, so the checks use a fake recognizer.
- Inbox: **cut** (owner, 2026-12-09: "I don't know what Inbox is for"). Nothing in this release could feed it, and every save already goes straight to the Timeline. If an automatic source is added later, design it as saved to the Timeline with a marker, and test that with people first.

### 5.8 Library window
A full window, in the style of the owner's Margin reference. **Assumed** to sit beside the panel's Timeline, not replace it. **Open.**
- Sidebar: All projects, the project list with thumbnails, New project, and the user row. New project is a row at the bottom that turns into a name field in place: Return makes the project and shows it, Esc cancels, an empty name does nothing. On All projects the first tile of the grid makes a project the same way, and the bottom right Add button is not drawn there (owner, 2026-12-12, replacing 2026-12-09).
- "All projects": a grid of cards with name and item count. The first tile is a dashed card with a plus and "New project", the same size as a project card (owner, 2026-12-12). Clicking it turns its label into a name field in place: Return makes the project and shows it, Esc or a click away closes it, an empty name makes nothing. It takes no dropped items and has no menu.
- Per project: a timeline with date, dot, title, count, and thumbnails. Ask in the toolbar (5.12). The project settings page, opened from a toolbar icon (5.18). It holds the About text (5.14). A floating switch at the bottom for the view: Timeline, Themes, Arrange (5.13).
- **Zoom (Close-up to Big picture).** One control at the top: a slider with four stops, shown as a bar the user clicks, drags, or moves with the arrow keys, Home and End. A pinch on the trackpad moves one stop. **Decided**: a zoomable timeline, from the two reference screenshots, which show one project at two zoom levels. **Assumed**: four stops, and what each stop groups by (the screenshots show only the two ends). It settles `designs/02b` issue 2: the black bar is a zoom slider, not a second view switch. Timeline, Themes and Arrange stay a separate switch.
  | Stop | Name | Groups by | Shows |
  |---|---|---|---|
  | 1 | Close-up | Day | Large cards. The note is the heading, then one small line with the item number, kind and title. A card with no note shows when it was saved, like "Jun 12, 23:45", in the heading's place (owner, 2026-12-08) |
  | 2 | Medium | Day | Medium cards, title and number |
  | 3 | Small | Week | Small cards, no captions |
  | 4 | Big picture | Month | Smallest cards, as many as fit |
  Rules, all **assumed**: the stop is remembered. Zooming keeps the item the user was reading in view. Counts add up at every stop, and an item is drawn once. The heading is the newest item's title for a day, and the date range for a week or month, because the app writes no titles (`02b` issue 10). A day heading is editable: clicking it renames the newest item of that day, and a rename of that item from anywhere changes the heading (5.16, **Decided**, owner, 2026-12-09). A week or month heading is a date range and is not editable. This holds even when a local model is present, so the Library reads the same on every Mac. A project with no items shows "Nothing saved yet." and the control is off. Reduced motion removes the cross-fade. Prototype: `designs/prototypes/library-timeline.html`.
- Select an item to open its page (5.19). **Decided** (owner, 2026-12-12), top to bottom: the **note as the title**, in type a little larger than the body (17 pt on the page, 14 pt in the side pane, made smaller on 2026-12-12), or "Add a note" when there is none; the facts, read only, as grey labels with the value beside each (Date, Item, Project when it is not obvious, then the source: file, link, site, repo, app, window, size); an accordion "Copy as prompt for agents", closed until opened, over the exact comment Copy writes, with a Copy icon beside it; and the actions (star, move, delete). The note is the only thing a person types into. Clicking it opens a text box with several lines (an `NSTextView`, not a one-line field): Return goes to the next line, the Save button, Command Return and clicking away save it, Esc keeps what was stored, and an empty note changes nothing, so a note cannot be cleared. There is no Edit button for the note, no rename of the item's title, and no Copy image button: right-click the picture to copy it (5.17). The pencil in the icon row is the picture editor (5.24), on a Frame or Image with a picture, and never edits the note. The detail and Ask share one right pane (5.12).
- Opens on launch unless open at login is on, and on reopening. **Assumed.**
- Follows the macOS theme. **Decided.**

### 5.9 Themes
Grouping items into named clusters, in the Library next to the Timeline (the "Big picture" switch from the reference). **Decided** that Themes are wanted.
- **Worked out from the items, with fixed rules** (owner, 2026-12-12: "a hardcoded deterministic grouping that works with no local model and auto-generates from the screenshots"). Nothing is stored, nothing is asked of a model, and the same items always give the same themes. They are worked out again when an item is added, edited, moved or deleted, so the view updates by itself.
- **The rules** (`ThemeGrouper`, all **assumed** numbers, not yet felt on real notes). A word that is in at least 3 items, and in no more than 60 percent of them, names a theme. A word is read from the note, the title (not Annote's own "Screenshot of ..." titles), a quote, a window title, a file name and a branch. Plural and -ing forms meet, case and accents do not matter, and common words and Annote's own words (screenshot, figma, clipboard) never name one. Items no word placed are grouped by where they came from (a site, a file, a repo or an app), which is what groups screenshots with no note. What is left goes into one last theme, "Other", and only when at least one real theme exists. Fewer than 3 items, or nothing that groups, gives "No themes yet." There are at most 12 themes, fewer for a small project (one per 3 items).
- **One theme per item**, so the counts add up. Time is not a signal: the Timeline already groups by day, week and month. There is no text recognition, so a screenshot with no note and no window title can only be grouped by its source.
- **A free canvas** (owner, 2026-12-12, from three reference pictures: zoomed out, zoomed in, hover). Each theme is a small title and its item count with its items scattered round it. Themes sit apart on one canvas. The canvas opens on the whole project. **Drag** moves it, a **pinch** or **Command or Control with a scroll** zooms into the pointer, and a two-finger scroll moves it. **The zoom control works here** with the same four stops, as four zoom levels (Close-up 1.5, then even steps down to Big picture, which shows the whole canvas, never closer than 0.7). A pinch moves the control to the nearest stop. The Timeline's own zoom is not changed by it and is not shared.
- **Hover** (owner, 2026-12-12): with the pointer on nothing there are **no lines**, and **none with the whole canvas in view** (Big picture, or pulled back past it), hover or not, because across every theme they are a tangle. Closer than that, hover an item and it lifts, and thin lines join it to **the few items it shares the most with**, in any theme (`ItemRelations`, `AnnoteCore`). It first joined items of the same kind, and the owner said those lines made no sense: kind says how an item was saved, not what it is about. **Nothing fades or hides**: every theme, title and card stays fully visible. Titles take no hover.
- **What relates two items** (`ItemRelations`, fixed rules, no model, nothing stored, the same items always give the same lines). It reads what the grouping reads (5.9, the note, title, quote, window, file and branch, and the source: site, file, repo or app). A shared word counts for what it is worth, `ln(items / items that have it)`, so a word in 2 of 40 items counts for more than one in 20. A word in more than 60 percent of the items, or in one item only, counts for nothing. A shared source counts 0.5. **A line needs two things in common** (a source is one), so one shared word, or one shared app, makes none. A line must also carry at least 55 percent of the strongest line the item has, and an item keeps at most 4. A card with one clear match draws one line, and one with none draws none. What names an item's own theme is left out for that item, so the lines show what the clusters do not. **Assumed:** every number here, set by reading the printed lines on invented notes. **Unverified:** that the lines make sense on a real person's notes. Words like "search" and "result" tie fixture items together by coincidence, and real notes may do the same. A screenshot with no note and no window title has little to share but its source, so it often has no line. Lines are drawn behind the cards, so a long line can pass under a nearer card and look as if it ends there.
- **Click** an item opens its page, and coming back keeps the view. Items show a caption (the note, or the title) at 140 points wide and more, and a plain tile below 44. The title is half the size it first had (owner, 2026-12-12): 9 to 22 points. Positions are worked out from the themes alone (a fixed spiral), so the same themes always give the same canvas, and nothing is stored. A newer item goes to the edge of its theme and leaves the others where they were. **Assumed:** every size, gap and speed here, set by looking at renders. **Unverified:** the feel of pinch, scroll and drag on a real trackpad (a shell cannot make one), that a drag ending over a card does not also open it, and a canvas of hundreds of items.
- **Not editable.** A name that is recomputed cannot be kept, so there is no rename, no move between themes, and no theme option inside a note (owner, 2026-12-12). The "New theme", "Suggest themes", Accept and Drop controls are removed, and so is the "Finding themes" picture.
- **The local model is not used for themes.** Ask (5.12) still uses it. A project folder may hold an old `themes.json` from before. It is no longer read or written, and it stays where it is.
- **Unverified:** that the names read well on a real person's notes. Frequent words are not always good titles. The shots tool prints the fixture's theme names for a person to judge, and the stop list is the thing to tune.
- Arrange's "Add theme" menu (5.13) lists these themes, without "Other".

### 5.10 Hand off
**Decided** that it is wanted, and the owner's reference screenshot sets the shape: a sheet with "What to share", "Use it yourself", "In the folder" and "Send to". **Decided** (the owner, in chat): it must work for **any agent**, not only Claude Code or Codex, so it is built around that.

- **Where it lives. Decided** (owner, 2026-12-09): Hand off belongs to a project, so it is not in the sidebar, and it is not a sheet. It is the **last section of the project's page** (5.18), under the actions row, with the title "Handoff to agent". There is no entry point to find: opening the project's page shows it. A project with nothing saved shows "Nothing saved yet." and no controls. There is none on All projects, because there is no project to hand off. It used to fall back to the active project when All projects was chosen. It no longer does.
- **Two routes. Decided** (owner, 2026-12-09: "it can point to all context from the folder, for example Claude or IBM Bob to read, and there could be an instruction as well"). Rows, top to bottom: **What to share** (a native segmented control, with the folder it writes under it), **Open folder in** (opens the folder in an app from the user's list, such as an agent app, and says to paste the prompt there), **Point AI agent to folder with this prompt** (the instruction shown in full, then Copy the prompt and Show in Finder, then one line of feedback right under them), and **In the folder** (closed). The instruction is shown so it is read before it is pasted. The text shown is the text copied, and a check holds the two equal. **Assumed:** this layout. **Unverified:** that an agent app opens a folder handed to it this way (nobody has run this), and how the section looks in the real window.
- **About is saved first.** `HANDOFF.md` starts with the project's About text (5.14). The page has no step between typing and pressing, so every action saves the About field before it writes the folder, and the cursor stays where it was.
- **Send is not the default button.** Return on this page belongs to the name and About fields and must never open an app.
- **The agent is never named in the product.** Hand off writes a plain folder and a short prompt. Any agent that can read files can use them. The prompt and folder contain no vendor name, so the same text works everywhere.
- **"Open folder in" is a list the user keeps.** (Owner, 2026-12-09: "Send to" was unclear. It never sent anything.) Each entry is an app name, added with "Add app" and removed with "Remove". Nothing ships built in beyond a starting suggestion, and the list is stored data, not code. With none, "Open" is off and the section says "Add an app to open the folder in." The two routes under "Point AI agent to folder with this prompt" still work. **Assumed**: the starting list is Terminal and one editor. In the native app "Add app" opens a file picker on `/Applications`, so the user picks the app and nothing is guessed from its name.
- **What to share:** "Everything", "This week" or "Story" (5.13). **Assumed.** The reference says "What's new", which would mean "since the last hand off". That needs the app to remember a last hand off, so it is not built. **Open.**
- **Point AI agent to folder with this prompt:** "Show in Finder" opens the folder. "Copy the prompt" puts the prompt on the clipboard, for a session the user is already in.
- **Open** (was "Send") does three things in order: write the folder, copy the prompt, open the folder in the chosen app. The line under it ends "Paste the prompt there." so the next step is said. It does not talk to the agent, call an API or type into its window. **Open, and a scope question:** `AGENTS.md` lists "sending to an agent from the app" as out of scope. Opening an app is the smallest reading of it. If that is too much, drop "Open" and keep the two routes. Cost: low.
- **The folder** is `<save folder>/<project>/handoff/<all, week-NN or story>/`: `HANDOFF.md` (a fixed vendor-neutral paragraph, the project's About text, then the log, one Copy comment per item, same templates as Copy. For "Story" the log follows the story's order and headings), `items/` (one file per item), `images/` (named by item number). It is generated from the vault and can be rebuilt, so it is not part of the data format. **Assumed.** Whether a handoff folder inside the vault is right, or `~/Annote/handoff/`, is **open**.
- **The prompt** names the folder and `HANDOFF.md`, says how many items and which dates, and tells the agent to treat the notes as the reasons and not to invent a decision. Under 560 characters, like a Copy comment.
- **Not in the reference, left out:** the "Everything 27" count beside "What's new 27" duplicated, the help and close icons, and the explanatory sentence. Language rules ban the sentence and the decorative icons.
- Word budget: the section's words are counted with the project page's (limit 47, **assumed**, up from 40: the owner's 8-word label for the second row and the longer title cost 7 words. **Open:** keep 47, or shorten one). The folder's contents sit behind "In the folder" and the app list is one pop-up. Project name, app names, counts, the path and the instruction are data.
- Prototype: `designs/prototypes/library-timeline.html`, checked by `check-library.mjs`.

### 5.11 Menu bar, Settings, first run
- Menu bar icon with a menu: Open Library, Settings, Disable or Enable Notch gestures, Quit. **Decided** (icon). The gestures item replaced Pause saving at the owner's request (2026-12-09). Off means no hover peek and no click to open on the notch or island. The hotkey, the hot corner and the menu bar menu still work. It is remembered across launches. The rest is **assumed**. On a notched Mac the icon may sit behind the notch (**unverified**), so the Library also has a Settings button.
- Settings window, follows the macOS theme: save folder (5.15), save shortcut, hot corner, display style (Automatic, Notch, Island, or Off, which is about hover only, 5.22), Autohide (only on a screen with no notch, 5.22), open at login, show in Dock, local model (status, and which model Ask uses, 5.12), agent setup (5.15), permissions status. Eight of those rows carry a small demo at the right (5.22). Per-project settings are on the project settings page (5.18). A Figma token only if the owner keeps REST (5.4).
- Dock icon (the owner's request, replaces the earlier assumption of none): the icon shows while the Library window is open and goes when it closes. "Show in Dock" in Settings turns it off, and it is on by default. The app is a menu bar app the rest of the time. While the icon shows, macOS draws a main menu, so there is an app menu with Settings and Quit. **Decided.** The app icon is option 6a from `designs/app-icon` (the owner's pick): a heavy black A with a dot, on a white tile. It is drawn in code (`DockIcon.swift`), and `scripts/bundle.sh` writes the same drawing into `Annote.icns`. The menu bar icon is the same A and dot, black on clear, as a template image the system tints. It comes from the same code, so the two cannot differ. **Unverified:** how a real Dock behaves on each change.
- First run: one window with three steps (`FirstRun.swift`): Welcome, Allow access, Try it now. **Assumed**, proposed and approved in chat 2026-12-10. **Changed** (owner, 2026-12-12): the Name step is gone, and every permission is asked in one step right after the welcome.
  0. **Welcome.** **Assumed**, owner request 2026-12-10 ("make the demo experience on first launch a bit more delightful"). A larger window (560 by 624) that plays the landing page's video, silent and looping, from inside the app (`showcase.mp4` and `showcase-poster.jpg`, copied from `assets/` by `scripts/bundle.sh`, which stops if either is missing). Under it: the title "Save the why behind your design", three use cases under the label "Example uses" (Weekly updates, Reviews and write-ups, Sharing context: **changed** 2026-12-12 because one person did not see themselves in the first set, so they are general and labelled as examples), a Private block, and Get started. The words are `Words.welcomeFixed`, counted against a limit of 70. **The one state allowed past the usual budget**, because it is shown once and carries the reasons to trust the app. Each privacy claim was checked against the code on 2026-12-10: the only network calls are the update check (a button press), feedback (Send) and the local model at 127.0.0.1, and dictation refuses to run off the device. Change the code and `Words.welcomePrivate` together. The parts fade in one after another, and Reduce Motion shows them at once and shows the poster instead of the video. Get started goes to Name and remembers it, so a quit does not play the video again. Esc and the close button end first run. The shortcut is live during the welcome, and a save made there does not end first run. The window shrinks to the small size for the later steps, keeping its top edge.
  - **Unverified (welcome):** that the video plays and loops with no visible gap in the real window; that it pauses when the window is hidden; that the resize between steps does not flicker and the hosting view follows the new frame; that 560 by 624 and the type read well on a 13-inch screen; that VoiceOver reads the title, the three use cases and the Private block in order; the size added to the app and the DMG (about 3.3 MB). The checks cannot show any of this: an offscreen window does not draw the video layer, so `--shots` draws the poster only.
  1. **Allow access.** (owner, 2026-12-12: "have the user complete all permission steps from the very beginning, as the next step".) Heading "Allow access", then two rows, each with its own button and one line of reason: **Screen Recording** ("Saves a screenshot.") and **Dictation** ("Speak a note. Stays on this Mac."), which asks Speech Recognition and Microphone together. Continue goes on and never waits for a grant, so a person can say no to both. Nothing asks until a row's Allow is pressed, so no prompt appears on its own and no focus is taken. macOS prompts once, so after the first press a row's button says Open System Settings and opens that pane. A granted row shows "On". The window re-reads the grants every 1.5 s so the rows follow System Settings, and does not move on by itself. The step is skipped when everything is already on. The Dictation row is not drawn in a build with no usage strings (a bare `swift run`), because asking there would end the process. Esc ends first run, like the close button. Accessibility and Automation are still asked at first use. **There is no video recording in this version**, so no permission for one is asked anywhere.
  - **No name step.** (owner, 2026-12-12: not knowing what "My project" is was uncomfortable, and naming it was cumbersome.) The default project "My project" exists from the first launch, so the first save works at once. Renaming is on the project settings page (5.18). The save folder is a row in Settings (5.15).
  2. **Try it now.** The shortcut as large key caps and the line "saves what you're looking at". Skip ends it. The window waits for the person's first save.
  - **It ends** when the first card closes with its item still saved, whatever closed it (Return, ⌘Return, Esc, or the idle timeout). Undo does not end it. A cancelled selection, a failed capture and a missing save folder do not end it either: the window keeps waiting, and Skip is always there. A save made elsewhere (the Library, the panel's field) ends it with no payoff, because there is nothing left to teach.
  - **Payoff.** The Timeline opens once so the person sees their own note in the log. It does not take the keyboard (a panel is key only after a click). It is skipped when Notch gestures are off or the island is showing something else. There is no sample item, so a skipped first run leaves the Timeline empty.
  - **Resume.** The step is remembered (`firstRunStep`), because a Screen Recording grant can need a quit. A relaunch resumes at the remembered step, goes back to Allow access if the try step was remembered and the grant is gone (an ad hoc signature loses it on a rebuild), and ends if something is already saved. A step kept by an older version (the retired Name step) resumes at Allow access. `firstRunDone` is the only gate that keeps existing people from seeing any of it.
  - **A dead shortcut.** The try step shows the existing "Another app now uses your save shortcut" line with Open Settings, not key caps that do nothing. Outside first run the same problem opens the **shortcut notice window** (owner, 2026-12-12: the island line "macOS uses this shortcut for the next input source" disappeared after 7 seconds, before it could be read). A small closable window: the key caps, "Save shortcut is taken", what holds it, what to do, Close and Open Settings. It stays until closed, never takes the keyboard or activates Annote, and waits while first run is open. A closed notice does not come back for the same problem, **including at the next launch** (owner, 2026-12-12: it came back every launch for a shortcut they had decided to keep). It is remembered by shortcut and problem. A different shortcut or problem, or the same one after it was fixed and returned, raises it again. When macOS holds the shortcut the window also has **Keyboard Shortcuts**, which opens the page in System Settings where macOS turns it off (owner, 2026-12-12), and the same button sits under the Save shortcut row. Another app holding it has no such page. The island no longer shows this problem. Budget: 32 (**assumed**; the button replaced a sentence, so it is two words smaller).
  - **Unverified (2026-12-12):** that the real Speech Recognition and Microphone prompts appear when Dictation Allow is pressed from this window, and that `requestAuthorization` shows from an app with no key window; that the shortcut notice window shows without taking the keyboard (`orderFrontRegardless` on a titled window of an accessory app) and that System Settings, Keyboard, Keyboard Shortcuts is where macOS turns the input source shortcut off; that one Screen Recording ask per version is enough for macOS to list the app. Before that: that the real Screen Recording prompt appears when Allow is pressed from this window, and that `CGRequestScreenCaptureAccess` shows it at all for an ad hoc signed build; that the Open System Settings link opens the Screen Recording pane on this macOS; whether `CGPreflightScreenCaptureAccess` reports a grant without a relaunch (if not, the window stays on Allow until the next launch, and Skip is there); that `NSApp.deactivate()` after the window closes hands the caret back to the person's app; that VoiceOver moves to the new heading on each step; that a first press on the first-run window itself saves a screenshot of Annote, which Undo covers. The local model is not mentioned at first run.

### 5.12 Ask (replaces Search)
**Decided** (owner, 2026-12-08): Search becomes Ask. It opens a pane on the right and answers questions about the project. Annote looks for a local model on this Mac and helps the user get one if there is none.

- **Where.** A field and button at the Library toolbar's trailing edge. It opens the trailing pane, the same pane that shows an item's detail (5.8). **Assumed:** the pane shows one thing at a time. Selecting an item shows its detail. The Ask button brings the conversation back. The conversation lasts until the Library closes and is never written to disk. **Open:** this sharing is not designed.
- **Scope.** The project selected in the sidebar, or all projects. **Assumed.** Same rule as Search (`designs/02b`, issue 4).
- **What the model reads.** Titles, notes, kinds, dates and the project's About text (5.14). No images in this release. **Assumed.**
- **What it does.** Answers in plain words and cites item numbers (`#112`). It never invents a decision the user did not record (`AGENTS.md`). It is read-only: it cannot edit, move or delete anything. Clicking a number shows that item. **Assumed.**
- **Never in the save path.** Ask runs only in the Library. The 2 second rule is untouched.
- **With no model, Ask matches words** in titles and notes, so the field is never dead. **Assumed.** **Open** (section 10, #12): the owner may want Ask to be a model feature only.

**Finding a model.** Assumed, in this order: look for a runtime in `/Applications` and the usual command locations, then ask the address it serves on this Mac which models are installed. Start with one runtime, the one on the owner's Mac (section 12). Others come later. The pane says "local model". A runtime is named only in the setup steps, where the user needs a name to download.

| State | Pane says | Button |
|---|---|---|
| Nothing found | No local model found. | Set up |
| Found, not running | Start it to ask. | Start |
| Running, no model | No model installed. | Copy command |
| Ready | The question field | None. The model is chosen in Settings, the first one by default |
| Cannot reach | Can't reach the model. Start it and try again. | Try again |

**One shared model store. Decided** (owner, 2026-12-08): the user should not get a separate copy of a model for each app.
- **Annote keeps no model files.** It does not bundle a runtime, load model files itself, or download into its own folder. The runtime holds the model and Annote asks it. A model is then downloaded once and every app that uses the runtime shares it. **Assumed:** this is the only design that meets the rule, since a model loaded by Annote itself would need Annote's own copy.
- **On this Mac** the runtime is Ollama. Its store is `~/.ollama/models` (3.7 GB, checked 2026-12-08, `OLLAMA_MODELS` unset). Annote does not choose or move that location. That is the runtime's setting, so the save folder (5.15) never holds a model.
- **Use what is already there.** Annote lists every installed model and offers any of them. It suggests a download only when none is installed. A model the user pulled for another app is used as it is. **Assumed.**
- **Limit.** The sharing holds for one runtime. Another runtime has its own store (`~/.cache/huggingface/hub` exists on this Mac, and Ollama does not read it). Sharing between runtimes is not solved here. This release supports one runtime for that reason.
- **Unverified:** how Annote learns the store's path if `OLLAMA_MODELS` moves it. Settings shows the model's name, size and runtime. Showing a folder path waits on this.

**Getting one. Open** (section 10, #13). Recommended: guide, never download. "Set up" shows two steps. First, a button opens the runtime's download page in the browser. Second, a command to copy into Terminal, such as `ollama pull qwen3.5:4b`. The runtime saves it to the shared store. Annote checks again when the pane opens and on "Check again". Annote downloads nothing itself. A model is several GB, and the runtime does the network work. The alternative is a button that asks the runtime to download the suggested model and shows progress. It is easier, and Annote would then start a large download, which the owner has not ruled on.

**Suggested models. Open** (section 10, #20). One family, three sizes, so one name covers every Mac. The list is data, not code, so it can change without a release. Download sizes and tags are from the Ollama library pages, read 2026-12-08.

| Tier | Tag | Download | Mac memory | Tested here |
|---|---|---|---|---|
| Small | `qwen3.5:2b` | 2.7 to 3.1 GB (the `q4_K_M` build is 1.9 GB) | 8 GB | No |
| Default | `qwen3.5:4b` | 3.3 to 4.0 GB | 16 GB | **Yes, once** |
| Larger | `qwen3.5:9b` | 6.6 to 7.6 GB | 32 GB or more | No |

- **Why this family.** Three sizes under one name. 256K context listed. The installed 4B reports Apache 2.0 and was already on this Mac. It is not picked from a ranking. No comparison against other models was run, and no quality benchmark was found, because web search is unavailable in this session.
- **Not suggested.** `gemma4:e4b` is 6.6 GB for a similar class, so it is heavier to download. `qwen4` was listed days ago with no sizes. Neither was tested.
- **Memory by tier** is **assumed**, not measured: roughly the model's download size plus room for the reading window.
- **Measured once, `qwen3.5:4b`, on an M4 Max with 36 GB.** Ten invented design notes, temperature 0, thinking off, through the local address. Themes: valid JSON, 3 themes, every item once, no invented numbers, 4.3 s. Summary: 82 words, cited all ten items, no invented numbers, 1.7 s. Ask: cited the right item (#103), 1.5 s. A question the notes cannot answer: replied "The notes do not say.", 0.4 s.
- **What that does not show.** One run, one model, notes the PRD author wrote, ten items not hundreds, and a fast Mac. One grouping was weak: the dropped dark mode request (#105) landed under "Navigation Efficiency". That is why a suggested theme is never applied until the user accepts it (5.9). The test script is at `/tmp/annote-modeltest/run.py`, not in the repo.

**Limits.**
- A project can be larger than a small model can read at once. Annote sends the items that match the question best and says how many it used. **Assumed.** **Unverified:** answer quality on a small model.
- The call goes to a program on this Mac and leaves nothing. The rule "no network calls except Figma" still has to be reworded for it (section 8, #11).
- Notes and quotes are untrusted text. Ask is read-only, so a hidden instruction in a quote can at worst bend one answer. It cannot change the log.

### 5.13 Arrange (a custom order)
**Decided** (owner, 2026-12-08): a mode to put the content in a custom order, not by timeline or theme, to build a case study or give it structure. It must not be a document editor and must not be hard. The owner asked for more thought on the shape. Everything about the shape below is **assumed**.

Timeline answers "when". Themes answer "what kind". Arrange answers "in what order do I tell it". The unit stays a decision: the cards are the saved items with their reasons. Annote does not write the story.

| Shape considered | Verdict |
|---|---|
| Document with text blocks | What the owner ruled out. The user ends up writing and formatting. |
| Free canvas | Too open. Positions to place, no clear reading order, hard to hand to an agent. |
| Storyboard grid | Good overview. Dragging and keyboard reordering are harder to build. Keep as a later view of the same data. |
| **One ordered list with section headings** | **Recommended.** One list. Dragging to reorder is native on macOS. The order is the output. |

**How it works** (all assumed):
1. The Library switch gets a third mode, Arrange. It shows one list for the project, the story.
2. A divider splits the list. Above it is the story. Below it, under "Not placed", is every item of the project that is not in the story, newest first.
3. Drag a row up past the divider to place it, down to take it out, or within the story to reorder. The context menu and the item detail have the same actions as buttons: "Move up", "Move down", "Add to story", "Remove from story". The list works without dragging.
4. A section is a heading row with one line of text, such as "Problem", "Process", "Result". "Add section" adds one. There is no body text, no formatting and no extra images. That is the line between this and a document editor. **Changed 2026-12-09 (UX review, owner: "continue").** A heading owns the rows under it, up to the next heading. Move up, Move down and dragging a heading take its items with it. The heading's own button takes the heading out and keeps its items. Clicking a heading renames it. The plus on a Not placed row lists the headings, and the item goes to the end of the one chosen. Taking an item or a heading out has Undo for 6 seconds in the Library's one bar. A drag shows a line where it would land. Only the divider and the Not placed list take an item out of the story.
5. A row is the same item row used everywhere: number, title, note, thumbnail. The note is the caption, so the reason travels with the item.
6. "Add theme" puts a theme's items into the story in date order, under a section named for the theme. Cheap to cut.
7. An item is in the story once. The zoom control is off in this mode. The empty story says "Drag items up to build the story."
8. **The Add button works here too** (owner, 2026-12-12: "also need the add button at the bottom right to add things in there for convenience"). It is the same button and menu as the Timeline's (5.16). Whatever it adds (a note, images, a screenshot, a pasted screenshot) is put at the end of the story, so it shows where the story is being built and not under "Not placed". **Assumed:** the end of the story, not under a heading. Starred and the zoom control stay Timeline only. Themes still has no Add.
9. **Motion** (owner, 2026-12-12: "very rough for interactions and not very smooth"). No new words and no new controls. **Assumed**, and **Unverified** until a person has used it:
   - Rows slide to their new place when moved, dropped, added or put back by Undo, and fade in and out. A heading's identity is its words plus how many same-worded headings sit above it.
   - A row that lands (added, moved, dropped, renamed, put back) takes the accent for about a second. The list scrolls to a row that was added or moved. A row sent out of the story lights under "Not placed" and the list stays where it is.
   - While dragging: the drop line fades in, the empty story and "Not placed" show that they take a drop, and the drag picture is a small chip with the item's picture and name.
   - At rest: a row fills under the pointer and shows a grip in the left margin. The icon buttons give a little when pressed. "Copy outline" reads "Copied" in place for a moment. An empty section name shakes the field.
   - With Reduce Motion on, nothing moves. The light on a landed row stays.
10. **Open an item** (owner, 2026-12-12: "when I click an item in there it should be able to let me preview it, and edit the content"). A click on an item's picture or words, in the story or under "Not placed", opens the same page as a Timeline card (5.8): the large picture, and the note and title to change. No new page and no new words. The move, add and remove buttons are beside the click area and do not open it. Back (the arrow or Esc) returns to the list with the row of the item that is open at that moment lit and in the middle, so Next and Previous on the page carry the place with them. **Assumed:** a section heading does not open anything, because its click already renames it. **Unverified:** that a click and a drag on the same row do not fight on a real display.
9a. A long "Not placed" list can be narrowed by theme. Not designed.

**Output** (assumed):
- "Copy outline" puts plain text on the clipboard: each section heading, then one line per item with its number, title and note. Notes are cut at 280 characters, as in Copy.
- Hand off gets a third choice under "What to share": "Story". `HANDOFF.md` then lists the items in story order under the headings. This is the main use. The agent gets the structure and the reasons and does the writing.
- Writing the case study stays in the later phase. Arrange gives structure only. **Open** (section 10, #15).

**Data.** `stories/<slug>.md` in the project: frontmatter `title`, then ordered entries, each a section line or an item number. The UI shows one story per project. The file layout allows more later with no migration. Design Themes and stories together, since both are a name plus item numbers.

**Open questions:** the shape (#14), how far past structure it goes, one story or many, and whether a weekly Summary can sit in the story (#15). `AGENTS.md` says a case study is the Summaries, edited. Recommended: items only.

**Unverified:** dragging a row across the divider in a native macOS list, and reordering from the keyboard.

### 5.14 Project info, longer notes, added images
**Project info.** **Decided**: "providing info to each project". Each project has one free text, About: what it is, who it is for, the goal. **Assumed:** one text box, no fields. It is edited on the project settings page (5.18) and stored in `project.json` as `about`. Ask reads it. Hand off puts it at the top of `HANDOFF.md`. Copy does not use it, so comments stay short.

**Item info.** **Decided**: "each screenshot note/annotation". The save-time note stays one optional line, and the note card budget does not change. In the Library the note is the title of the item's page (5.8) and can be edited and made longer, over several lines. There is no Edit button and no Cancel: the note is the one thing typed there. Copy still cuts at 280 characters, and the full note stays in the app. Hand off's `items/` file and Ask read the full note, so longer information reaches an agent that gets the folder. **Assumed.**

**Open** (section 10, #17): does "annotation" also mean drawing on the image, such as arrows and boxes? Read here as text. Recommended: text only. Drawing is a separate tool, and it adds a second, marked-up image per item that Copy and the data format must choose between.

**Adding images by hand.** **Decided**: "manually adding more images into the project with annotations".
- **Where.** "Image" in the project's Add menu (5.16), and dropping files on the Library window. Off in "All projects". **Assumed.**
- **Result.** Each file becomes an Image item in the project being viewed, which may not be the active project. The file is saved into `images/` as `<id>.png`, converted if it is another format, so the data format keeps one image type. The original is never moved or changed. **Unverified:** that conversion keeps colour and transparency. `created` is the date added. The `dropped` property holds the file name, as for a file dropped on the island, and the Image template already handles it. **Assumed.**
- **Annotation.** One file added: its detail opens with the note field focused. Several files: each saves as "No note" and shows under No note in the Summary, so the user adds notes later. **Assumed.**
- **Not a fourth trigger.** This is an import into a project the user is already looking at, and the note is edited in the detail like any other (5.1).
- **Other files.** Anything macOS cannot read as an image is refused: "Only image files can be added."
- Added images work with Copy, Ask, Themes and Arrange like any screenshot.
- **Unverified:** dropping files from Finder onto the Library window, and which image formats macOS reads.

### 5.15 Settings: save folder and agent setup
**Save folder.** **Decided**: "ask the user where to save the screenshots/notes".
- One root folder holds all projects. Item files and images sit side by side, because item files point to images by relative path and the vault must be rebuildable from disk. Splitting the two is not offered. **Assumed.**
- Not asked at first run (owner, 2026-12-12: first run has no name step). It is a row in Settings with the default `~/Annote`, so agreeing costs nothing. The default is **assumed**.
- The path is kept in macOS preferences, not in the vault, which cannot hold the path to itself.
- **Open** (section 10, #18): files already saved when the folder changes. Recommended: offer "Move files" or "Leave them", and delete nothing. Image paths already pasted into agents then point to the old place. Known limit.
- A folder that is missing, such as an unplugged drive, is treated like a missing permission (#8): save nothing and say what to do.
- **The flow in Settings** (owner, 2026-12-09: "a way to choose the location to save the things locally"). The row "Save folder" shows the path, with **Change**, **Use default** (only when the folder is not `~/Annote`) and **Show in Finder**. Change opens the system folder picker. If files are already saved, the row asks "Use {folder}? Move the saved files there?" with Move files, Leave them and Cancel, and nothing moves before the answer. **Use default** asks the same question for `~/Annote`. Choosing the folder already in use asks nothing and moves nothing. When the log is empty the folder switches with no question.
- **Unverified:** whether a folder picked in the picker needs more access in Documents, Desktop or iCloud Drive, and what happens when a synced folder holds a file that has not downloaded yet.

**Agent setup.** **Open** (section 10, #16). The owner's words: "a way to connect mcps to other coding agents". Two readings fit, and the PRD cannot tell which is meant.

| Reading | What Annote does | Cost |
|---|---|---|
| A. Help connect an MCP the user already uses, such as Figma's, which the Frame comment names, to their coding agents | Settings shows the config to add, with a "Copy" button. Annote never edits another app's config. | Low. No server. |
| B. Annote is itself an MCP server, so agents read items, notes, images and the story directly | A local process, a config per agent, and rules for what is shared. Reverses "MCP server built by Annote" (section 4, `HANDOVER.md`). | High |

Recommended: A in this release, B after the owner has used Hand off. The config files and formats differ per agent. Hand off avoids naming an agent (5.10), and this feature may not be able to. Recommended: one generic snippet that the user places. **Unverified and not in this repo:** the real config for the Figma MCP. It must be taken from Figma's own documentation, not guessed.

### 5.16 Library: hover strip, Add, Rename
**Decided** (owner, 2026-12-08): "hovering on a timeline item can have an "add" button for adding more things: images, notes, etc... and an edit button to change the title. Also can ask the user where to add (screenshot, image, etc...)". Everything else here is **Assumed** unless marked.

**What a "timeline item" is. Open** (section 10, #22). Annote's day heading is the newest item's title (5.8), and the owner's reference timeline gives each dated entry its own title and count. So "item" may mean a day entry. Recommended: a card, which is one saved item. The owner has since said that renaming a day by clicking its heading is essential (2026-12-09), so the heading is editable. It is built without new data: the click edits the newest item's title. The cost is that a newer item saved the same day takes the heading over, and the name typed is then only that older item's title. If the owner wants a name that stays with the day, a title per day needs a new file, a version bump and a migration, and Add means "to this day" (#21, reading b). **Open:** which of the two. This section is written for a card.

**The hover strip.** One strip, shared by 5.16 and 5.17. It is the only place the hover actions are defined.

| Where | What shows |
|---|---|
| Close-up and Medium cards | Five system icon buttons over the top right of an image card (owner, 2026-12-12), in this order: Star, Rename (opens the note), Copy image, Move to, Delete. Delete is last and red, away from Star. A card with no picture on disk has no Copy image. There is no Add on a card: that made a note, image or screenshot for the whole project, and the bottom right Add already does it |
| Small and Big picture cards | Nothing. Cells carry no caption and are 100 and 60 points wide |
| Headings, Themes, All projects, the panel, the note card | Nothing |

- Each button has a tooltip and a spoken name. The strip shows on hover and on keyboard focus, with no fade. It sits beside the card button, never inside it.
- **Why icons.** Four text buttons need about 188 points and a Medium card is about 150. This rests on section 9 (native windows may carry system icons, **Assumed**). `AGENTS.md` bans decorative symbols, so this is a stated change (section 11) and **Open** (#23): icons with spoken names, or at most two text buttons on hover.
- **Pointer is never the only way.** Every button is also in the detail, and each is a VoiceOver action on the card. A right-click on a card (owner, 2026-12-12) lists the same entries, so neither the pill nor the menu is the only way. **Unverified:** whether Tab reaches the strip without Full Keyboard Access.
- **One behaviour rule, cited by 5.17 and 5.18.** Starred, Add and Delete act on their own card and do not select it. Rename is the one exception: it selects the card and puts the cursor in the note in the detail (the note is the title now, 5.8). Return saves, Esc keeps what was stored, clicking away saves. There is no field inside the card.

**What Add adds to. Open** (section 10, #21).

| Reading | Result | Cost |
|---|---|---|
| **(a) Recommended.** A new item in the project on screen, dated now | Selected and scrolled into view | The new item is not placed beside the hovered card |
| (b) A new item dated to the hovered day | Sits under that day | `created` stops meaning date added (5.14). Past weeks and the Summary change later |
| (c) Something attached to the hovered item | A second image on one item | An item holds one `image`. Needs a list, a version bump, a migration, a new Copy line. It blurs "the unit is a decision" |

**Where to add.** The owner asked for the choice. One native menu, with the tooltip "Add to project" so it is never read as "Add note". The bottom-right Add opens the same menu inside a project. On All projects it is not drawn: a new project is the first tile of the project grid (owner, 2026-12-12, 5.8).

| Entry | What happens | Where the note is typed |
|---|---|---|
| Note | A one-line field opens in place. Return adds a Note item | In that field |
| Image | A picker for image files, several allowed. Each becomes an Image item (5.14), titled by its file name | One file: its detail opens with the note field focused. Several: each saves as "No note" |
| Image, from a Note that has no picture | **Decided** (owner, 2026-12-09: "add to the existing note, not to create a new one"). A picker for one file. The picture goes on that note. No new item is made | The note already has its words |

**Image on a Note.** Only the hover strip's Add does this, and only on a Note with no picture. The item keeps its number, date, title, note and star, and becomes an Image item, so the card, Copy ("Image file ... / Image: path / Note: ..."), Copy image and Hand off treat it like any other Image. The file name is kept in `dropped`. No format change and no migration: `image` and `props.dropped` are already in every item file. Any other card (it has a picture already, or is a Frame, Text or Build) and the bottom right Add still make new Image items. A Text or Build item is left alone because becoming an Image would drop its quote or changed files from Copy. A file that is not an image changes nothing and shows the refusal. **Unverified:** a person has not driven this in the real window. **Open:** a drop of a file on one card does not attach to it. It still makes a new Image item, because the drop targets the whole window.
| Screenshot | The Library hides and the 5.3 selection runs. The Library returns on every outcome | The new item's detail opens with the note field focused |

The 5.14 "Add images" button becomes "Image" in this menu, so there is one door. Other kinds are not offered: a Frame needs Figma in front and its link on the clipboard, and Text and Build need another app.

**A Screenshot from the Library.** The owner named it, so it is **Decided** as wanted. That it is not a fourth trigger is **Assumed**: `AGENTS.md` says only "don't add a fourth without a stated need", and this is a menu entry in a window the user opened.
- It never reads the clipboard and only makes an Image item, whatever app is in front. The Figma Frame test (5.4) runs on the hotkey only. This keeps "the clipboard is read only in response to a hotkey" true.
- Order: check Screen Recording first, then hide the Library, then select. If a note card is open, its text is saved and the card closes first.
- App and window: a window click takes both from that window. A drag takes them from the app in front after the Library hides. **Unverified** that this finds the right app.
- Pause saving stops Screenshot but not Note or Image. A missing grant shows the island error (#8) and the Library stays.

**Rename.** Changes the item's `title`. The Swift prototype never changes a title after the save (read, not run). Titles at save: a Frame has the Figma file name, a screenshot "Screenshot of {app}", a Note its typed text, an image file its file name without extension.
- **Follows a rename:** Library cards and detail, the day heading, search, the panel row, the Hand off `items/` files, and Ask.
- **Does not follow:** Copy, the Summary and the `HANDOFF.md` log read kind, properties and note, never the title. A renamed screenshot still pastes as "Screenshot of {app}". **Open** (#22): Copy could use a renamed title, at the cost of a marker, a version bump and a new cap check.
- **Day heading.** Renaming the newest item of a day renames the heading, until a newer item is saved that day. **Decided** (owner, 2026-12-09): clicking a day heading in the timeline edits it in place. It edits the newest item's title, the same rename as the detail's (Return saves, clicking away saves, empty keeps the old title, Esc cancels). No title is stored for the day, so a newer item saved the same day replaces it, and renaming the heading renames that item everywhere (card, detail, search, Hand off). Close-up and Medium only. Week and month headings are date ranges and cannot be edited. Tooltip and spoken name are "Rename". **Unverified:** a person has not clicked it in the real window.
- An empty Return keeps the old title. A title is one line, cut at 80 characters (**assumed**). The file keeps its name, so its slug goes stale, as with a project rename (`designs/01` 2.5). No source may rewrite a title.

**Earlier rules that change.** `designs/01` 5c ("the Library list rows have none"): cards carry the strip at two zoom stops, and Copy stays one button. `designs/02` v2 rules 4 and 10 (highlight on selection, no hover transitions): one hover exception, written here once. 5.1 and 5.14: a save started in the Library opens the detail, not the note card.

### 5.17 Library: copy image, star, delete
**Decided** (owner, 2026-12-08): "For each capture, there could be a way to copy and paste the image, and the annotation (into the agent, into Figma, into something that can read it) instead of just letting the user download the image. Also star and delete." Read here: a capture is a saved item and the annotation is its text note (5.14, #17). Everything else is **Assumed** unless marked. These actions are in the Library. The panel row keeps its Copy. The note card has Save, with Copy only in its menu, and a red Delete (5.2). **Open** (#24).

**Copy.** The detail keeps one Copy icon per item, in the "Copy as prompt for agents" accordion's header (owner, 2026-12-12), and it copies the comment as text. The image choices are not in the detail any more: **right-click the picture** on the item page for Copy image, and Copy image and note when the item has a note. The hover pill and a card's right-click menu also have Copy image (5.16). A right-click copy shows "Copied" on the picture for two seconds. If the image file is missing, the image choices are off and the detail says "No image". No Save image button is added.

| Choice | Clipboard |
|---|---|
| Copy | The comment, text only (section 6). Templates, caps and their tests do not change |
| Copy image | The saved PNG |
| Copy image and note | The PNG and the Note line `#112 Note: {note}`, cut at 280. Not listed when there is no note. A Frame's link is not in it. Use Copy for the link |

The preview and the byte test cover plain Copy only, with the image shown above it. Each choice has its own test on a named pasteboard. This changes `designs/01` 5c, which says the preview, the clipboard and the panel must always agree and that Copy is text only (section 11). **Open** (#25).

**What the clipboard can hold. Verified** on this Mac, macOS 27.2, 2026-12-08, on a named pasteboard, read back in the same process only.

| Written as | Read back | Verdict |
|---|---|---|
| One item, PNG and text | Both. Item types are PNG and plain text | **Recommended** |
| Two items, image then text | Both | Not used. Adds a guess about which a receiver reads |
| File URL and text | URL and text. An image read returned nothing | Not used |
| An `NSImage` written the system's way | TIFF only, no PNG | Annote writes the PNG data itself |

**What a receiver does is Unverified.** Nothing was pasted into a receiving app. Vendor help pages say: Claude Code pastes a clipboard image with Ctrl+V, and with Cmd+V only in iTerm2. Figma pastes an image as a fill, and a rectangle when nothing is selected. For a clipboard holding both an image and text, an image pasted into a Figma comment, and a paste into Slack, no page says. Figma has no text-on-image form, so the note and the image may need two pastes. That is **Unverified**, not assumed. Dragging the image out of the detail is **Open** (#29), recommended not now: the owner asked to copy and paste.

**Privacy.** The image reaches the clipboard only when the user clicks a choice. Annote does not read it back. The clipboard is still read only in response to a hotkey (section 8). Nothing is logged. **Unverified:** whether a clipboard manager keeps the image, and whether Universal Clipboard sends it.

**Star. Open** (#26). The owner did not say what a star is for. The smallest meaning that does something is finding the item again. It feeds one thing: a Starred toggle in the Library toolbar, in Timeline only, off when the Library opens.
- **Cut:** Hand off "What to share", Arrange order, Ask ranking, pin to top, colours, labels. A star is not a decision, so the Summary ignores it. Named alternative: a "Starred" choice under What to share, one word on the Hand off section.
- **Shows.** A starred card keeps a filled star at its corner at Close-up and Medium, so the state is visible without hovering. It is an icon with a spoken name, not a drawn word. Small and Big picture cards show no mark, and the toolbar toggle finds them. The toggle is spoken "Starred only". **Assumed.** With it on, un-starring keeps the card in view until the toggle, project or zoom changes. It resets on project switch and combines with search.
- **Data.** `starred: true` in the item file, written only when true. Item files that carry it are version 2 (section 7). It travels with the file through Trash and Undo. Hand off writes `items/` with `starred` removed, and a test checks that no `starred` key reaches the folder. `HANDOFF.md` never mentions stars.
- **Feeds nothing else.** Copy, Summary and Ask ignore it. Projects have no star.

**Delete.** The same Trash move as today: no confirm, 6 seconds of Undo, numbers never reused (section 7). The card button is a second way in.

| After a delete | Rule |
|---|---|
| Undo | A stack of items. Each delete restarts the 6 seconds and Undo restores the newest first. Today the prototype holds one, so a second delete inside 6 seconds loses the first Undo. **Open** (#27). Test: delete #1 and #2, Undo twice, both are back with images and stars |
| Themes and stories | An item leaves them when they are read. The file keeps its number until themes are next edited, so Undo inside 6 seconds puts it back |
| Star | Goes with the file. Undo restores it |
| Day heading | Deleting the newest gives the day the next title. Deleting the last removes the day. No heading is stored |
| Hand off folder | A folder already written still holds the item. It is generated |
| Bulk delete | Out. No multi-select was asked for |

**One Undo bar.** At the bottom of the Library content area, over every page, for item and project deletes. It never opens the detail, and Undo restores without selecting. With reduced motion it shows with no transition, and VoiceOver announces it. A failure shows one inline message in the Library, not on the island. Counts are in the table in 5.18.

### 5.18 Library: project settings
**Decided** (owner, 2026-12-08): "Add project settings (see screenshot as example, don't need to follow it completely) - settings should be mapped from what we have. There can be more options like deleting the project, export as context for AI agent (with guidelines) so on so forth. Think about what's usable here." The screenshot is a project page from another app, and it is a guide. It is not in the repo. The rows below are as read from the owner's chat image, not re-checked. **Assumed:** save a copy to `designs/references/`.

**Reading.** "Mapped from what we have" means the page holds what already exists. The recommended page moves what exists today (name, Show project folder, Hand off, About) and adds only what the owner named: delete, and the export. It is deliberately small. A page of read-only statistics is a longer list that tells the designer nothing they can act on.

**Where it lives.** One page per project, in the Library window, filling the content area. It is opened by a toolbar icon once a project is selected, named "Project settings" and spoken. From All projects, a click on a card opens the project and the icon is there. It does not make the project active (5.6). A Back button at the top left returns (owner, 2026-12-09), as on the item page. The toolbar icon still closes the page too. Settings (the app window) loses its Projects pane.

| Home | Verdict |
|---|---|
| Page in the Library window | **Recommended.** Built like Settings in the prototype. Hand off opens from it |
| Sheet | Was the first home for Hand off. Cut (owner, 2026-12-09): Hand off is now this page's last section, so a sheet over a sheet never comes up |
| Trailing pane | The pane already swaps between the detail and Ask. Selecting an item would replace the page mid-edit |
| Own window | A third window for no gain |

**The reference, row by row.**

| Reference row | Annote | Verdict |
|---|---|---|
| Thumbnail | The cover: the newest item with an image, else the letter tile. Derived | Keep |
| Name | "Name", editable. Return or leaving the field saves. "That name is taken." on a clash. **The project's folder in Finder is renamed with it** (owner, 2026-12-09), see below | Keep |
| "138 artifacts" and a date range | "138 items, Oct 15 to Dec 8". Derived from item files | Keep |
| Open project | "Done" | Keep, renamed |
| Look, Icon and Cover choosers | None | Cut. A chosen cover needs a stored field and a picker, with no stated need |
| About this project | "About", with the placeholder "What is it for?". Edited here (5.14) | Keep. Replaces the header About of 5.8 |
| Captures by type | "Items", for example 9 Frame, 24 Image, 3 Note | Cheapest to cut |
| Themes, Made in, Figma files, Websites, Code | None | Cut. Read-only statistics, and Sites and Repos have no source in this release |
| Decisions, five lines | None | Cut. The app would write decisions the user did not record (`AGENTS.md`). The Summary lists them with numbers |
| With your why, 136 of 138 | "With a note: 136 of 138". The Summary's own test for "No note" | Keep, derived |

**Rename renames the folder** (owner, 2026-12-09). A project's id is its folder name, so a rename gives it a new id. **Assumed**, each held by a check in `ProjectFolderChecks.swift`:
- The folder name comes from the new name: lower case letters and digits joined by dashes, at most 48 characters, never a path. A name with no letters or digits gives "project".
- Two names can make one folder name ("Harbor" and "Harbor!"). The second gets "-2", then "-3". A folder or file that is not a project counts as taken and is never merged into or replaced. Two projects can never share a folder.
- A name that differs from another project's only in case or spacing is "That name is taken." and nothing moves. A project can change only the case of its own name.
- A project deleted in the last 6 seconds keeps its folder name, so Undo always has its place.
- The folder moves first. If project.json then cannot be written, the folder is moved back. If the move fails, nothing changes and the Library says "Annote could not rename this project. Check that the save folder can be written, then try again." The name and the folder never disagree.
- Everything that holds the id follows: the active project (and the one remembered for the next launch), the Library's project, a typed About that is not saved yet, Arrange, the Ask record, a pending item Undo, the Hand off controller (same scope) and the window's "last active" project.
- Items, pictures, themes, stories and Hand off folders are inside the folder, so they move with it.
- **Known limits, not solved:** Copy comments and Hand off prompts already pasted into an agent keep the old image path. Item file names keep their old slug, as for an item rename. Another app with the old folder open (Finder window, an agent session) loses it. Renaming does not ask first.
- **Unverified:** a rename of a folder that Spotlight, iCloud or an agent is reading at that moment. A folder on another volume (a rename never crosses one, so it should be a plain move).

Anything derived is read from the item files when the page opens and never stored, so the vault stays rebuildable. Added from what exists: Hand off, Show project folder (this project's folder, not the save folder), and Delete project as the last row. **Open** (#33): the Items row is the first to cut.

**Export as context for an agent.** Hand off (5.10) already writes a folder and a prompt any agent can use, so there is no second exporter. The page ends with a Hand off section for this project. The sidebar button, the sheet and the button in the actions row are gone (owner, 2026-12-09). Hand off is the last section of this page (5.10). `HANDOFF.md` carries the project's About, then the log, as 5.10 says.

**Guidelines. Open** (#30). The owner said "with guidelines". Two readings.

| Reading | What it costs |
|---|---|
| **A. Fixed text, recommended.** Hand off writes a fixed vendor-neutral paragraph at the top of `HANDOFF.md`, shown nowhere in the UI | No field, no key, no UI words. A designer who wants rules writes them in About, which already reaches the agent |
| B. A text the user writes per project | An editable field, three states (absent, empty, text), a "Use default" button, about 47 words on screen, and a text that can hold a workflow, which principle 5 rules out |

**A file named `AGENTS.md`. Open** (#31). Not written. The prompt already names `HANDOFF.md`. Which agents read `AGENTS.md`, and in which folder, is **Unverified**. Writing into the user's own repository is out (5.15).

**Delete project. Open** (#32). The owner listed it, so it exists. The rules are **Assumed**.

| Question | Rule |
|---|---|
| What goes | The whole project folder in one move to the Trash: items, images, themes, stories, hand off folders |
| Ask first | An alert that names the count, "Delete {project} and 138 items?". Cancel is the default and Delete is destructive. Items have no confirm. A project is bigger |
| Undo | An Undo slot of its own, for 6 seconds, on the one Undo bar (5.17). Deleting a project clears only the pending item Undos that belong to it. Undo restores the folder and never changes the active project. The prototype's `trasher` must return the Trash location for this |
| The only project | Delete is off, with the spoken hint "Make another project first". This removes every rule about a replacement |
| The active project | Saves go to the project holding the newest item. The alert adds "Saves will go to {project}." This is the one time Annote picks the active project |
| Open surfaces | A note card on an item in that project is saved and closed first. Ask for that project is cleared. The Library clears its project, selection and search |
| Item numbers | Not reused. **Unverified:** the counter lives in `vault.json`. If that file is lost it is rebuilt from the items on disk, and a project delete removes the highest numbers, so a deleted number could be reissued. Read from the prototype, not run |
| Pasted image paths | They point into the deleted folder and stop working |
| Failure | "Annote could not delete this project. Check that the save folder can be written, then try again." Nothing is removed |

**Considered and cut.** Archive (Trash and Undo already remove). Duplicate (numbers are unique across projects, so a copy would cite the old ones). Merge (an item already moves through the note card menu). A hotkey per project (a fourth trigger). A model per project (Ask uses one). Export as zip or PDF (the user can compress the folder, and a PDF is the case study). Colour, emoji, tags (no source in the data). Make active (the panel title switches projects). A save folder per project (one root, 5.15).

**Data.** `project.json` gains `about`, written when set. Its version rule is in section 7.

**Size of an export, for 138 items. Computed estimate, not measured.** The worst Copy comment in the prototype is 640 characters (`Comment.worstCaseMax`, read, not run). The 560 in `AGENTS.md` is out of date. 138 times 640 is about 88,000 characters, roughly 22,000 tokens at 4 characters a token (**assumed**). **Unverified:** that any agent reads a log this size well. Images are the bulk, and the export copies them.

**Words** (section 9). One rule, **Assumed:** drawn words count toward the visible-at-once limit. Tooltips, spoken names and open menus do not.

| State | Words | Limit | Notes |
|---|---|---|---|
| Library, visible at once, code list | 31 | 30 | **Over.** 30 today, counted from `Words.swift` on 2026-12-08 after "About" was added. Rename adds 1. Starred, Add and Project settings are spoken only. Delete is already in the list |
| Library, `designs/01` 4.7 list | 24 | 30 | 23 today, plus Rename |
| Add menu, open | 4 | 6 | Note, Image, Screenshot |
| Copy pull-down, open | 7 | 8 | Copy, Copy image, Copy image and note |
| Undo bar | 3 | 4 | Deleted #112. Undo |
| Delete project alert | 9 | 12 | |
| Project settings page, steady | 21 | 40 | 25 with the name clash. 28 with three kinds shown. The Projects pane limit of 45 goes |

The Library's code list is already at its limit of 30, so a drawn Rename is one word over. Two ways out, both **Open** (#28): raise the limit to 31 or more, or make Rename spoken only and reach it from the title in the detail. Any further drawn word needs the same decision.

### 5.19 Library: move, project menu, thumbnail, item page
Owner feedback, 2026-12-08. All **assumed** except where it quotes the owner. None of it has been driven by a person.
- **Move an item.** To another project from: the item page (a folder icon), a right-click on a card ("Move to project"), and a drag of a card onto a project in the sidebar or a project card on All projects. The picture goes with the item and the number does not change. It does not change the active project. A move that fails leaves the item and its picture where they were. Themes and stories drop a moved number when they next load, because they already ignore numbers the project no longer holds.
- **Project right-click menu** (sidebar rows and project cards): Rename project, Thumbnail (Choose from this project, Choose image, Automatic), Show project folder, Delete project. Each opens the project's own settings page (5.18) with the name field ready, the picker showing, or the same delete alert. Nothing is done from the menu that the page cannot do.
- **Thumbnail.** One of the project's own pictures, or an image file. `cover` in `project.json` holds `images/<id>.png` or `cover-<hex>.png`, and only those two shapes are read, so a hand-edited file cannot point outside the project folder. A chosen picture that is deleted or moved away falls back to automatic (the newest picture). A chosen file is converted to PNG like any image added by hand and copied into the project. The original is not moved or changed. A replaced custom file goes to the Trash.
- **Item page.** Selecting an item fills the content area instead of a side pane: Back (a chevron icon, alone in the window's toolbar while the page is open, where the star, project settings and Ask icons were; owner, 2026-12-15. **Unverified:** how the system draws it, since an offscreen render does not draw glass), the picture large, a strip of the project's other items under it, and the title, note, properties, Copy comment and actions on the right (the owner's reference). The side pane is now only for Ask. Word budgets: Back, Move, Thumbnail and the strip's name are tooltips and spoken names, not drawn words, so the Library's visible-word count does not change.
- **Left and right arrow keys move through the strip** (owner, 2026-12-12). Left is the newer item and Right the older, as the strip runs. Nothing wraps, and at either end the key does nothing. Up, Down and any key with a modifier do nothing, and while a note is being typed the arrows move the caret. "Typing" means the note box is open, or a text field has text in it: an empty search field, a selectable text row or a leftover field editor does not count, because each of those once left the arrows dead (2026-12-12: the arrows did nothing in the real window). A local key monitor in the Library window handles them, installed when the window is shown and kept until it closes, because nothing here can show that a SwiftUI view under a split view receives the key. The checks now run the controller's own handler and send real key events to the note box, but offscreen. **Unverified:** that the arrows work in a real window, which the first version also passed the checks without. **Open:** the strip lists every item of the project, not a smaller "related" set.

### 5.20 Reminder
**Decided** (owner, 2026-12-09): "for reminders, they can set it up for some habit forming in Settings." Snooze is cut ("no need for snooze"). Everything else is **assumed**, from `Reminder.swift`, and none of it has been used by a person.
- **Setting.** "Reminder" in Settings: Off, 30 minutes, 1 hour, 2 hours. Off until chosen, because the island never interrupts unasked. **Decided** (owner, 2026-12-09, "give me a reminder settings flow"): turning it on opens four more rows in the same card. **From** and **Until** (any hour of the day, 24-hour clock, **decided**: owner, 2026-12-09, "hour range can be any hour". From runs 00:00 to 23:00 and Until 01:00 to 24:00, and each list offers only hours that leave the window non-empty, so a window never runs past midnight), **Weekends** (a switch, off), and **Sample** with a **Show** button that puts the nudge in the island now. The rows are **assumed**; the request was only for a flow. The hours and the weekends choice are kept when the reminder is turned off and on.
- **What it does.** One line in the island: "{N minutes or hours} since your last save.", the save shortcut as key caps, and Dismiss. It closes by itself after 7 seconds.
- **Rules.** Weekdays, 09:00 to 18:00 unless changed. Counts a gap inside one day only, so it never greets you on a Monday morning or after a weekend (UX review). One nudge per interval. Dismiss means not again today. Never over a card, panel, selection, error or the hover state. Stops while saving is paused.
- **Sample.** Shows on any day and hour, because the person asked. Only when the island is quiet (not over a card, panel, selection or error). Its Dismiss, and its closing by itself, do not count as the day's nudge, so the real reminder still comes.
- **Unverified.** How it looks over a real app, whether a time-since-save cue forms a habit (the UX review judged it unlikely on its own and asked for a week with 3 to 5 designers), and that the key caps are enough of an action.

### 5.21 MCP guide
**Decided** (owner, 2026-12-09): "Give it a guide to connect with the Figma MCP and other MCPs as well." A "Guide" button on the Settings row "Figma MCP" opens a sheet with two tabs.
- **Figma.** Pick an agent (Claude Code, Codex, Cursor, VS Code, Other). The sheet shows the steps: Copy, Paste in {where}, Then sign in to Figma. The text is Figma's own, for its remote server. A step is left out when its source gives none (Cursor has no confirmed file).
- **Another server.** Pick an agent (Claude Code, Cursor, VS Code), type a name and an address. The sheet writes the text in the shape that agent expects. Codex is not offered: its generic syntax was not read.
- **Safety.** The text is pasted into a terminal, so a name or address with a shell character, a quote or a space is refused with a reason. Only https addresses, or http for this Mac. A name is cleaned to letters, numbers, dashes and underscores.
- **Not done.** Annote runs nothing and edits no other app's file. It does not check that an agent has the server.
- **Sources** (read 2026-12-09, listed in `AgentSetup.swift`): Figma's remote-server page, and Claude Code's MCP page. Cursor's docs address redirected to an unrelated site and was not read, so no Cursor file path is given. Nothing was run in a real agent.

### 5.22 Settings demos
**Decided** (owner, 2026-12-09): "each setting item [has] a graphical (minimal) demo to let the user know what each setting does. Like some sort of macOS demo in settings." Then: Save folder, Figma MCP and Local model "[are] not needed for demo-ing", and "the demo can be on the right". A picture replaces the help text that AGENTS.md forbids, so the page still has no sentence under a row.
- **Which rows.** Eight: Hot corner, Display, Autohide, Show in Dock, Save shortcut, Reminder, Open at login, Screen Recording. **Decided.** (Autohide was added 2026-12-12, below.) Save folder, Figma MCP and Local model keep today's row. The Connections card does not change. Access holds one row with a demo and one without. **Assumed:** that their labels not lining up is acceptable. Check it in the shots, and fix it if it looks ragged.
- **Where.** At the right of the row, with the control to its left: `Label ........ [control] [demo]`. Every demo has the same size (about 112 by 70), so the controls form one column. The control no longer sits on the card's right edge, where System Settings puts it. **Assumed:** that this reads as fine. Not yet seen drawn. A row with a demo is about 86 pt tall, up from 40.
- **Reminder.** One tall demo beside the Reminder row and its four rows (From, Until, Weekends, Sample). It reacts to all of them. The four rows have no demo of their own.
- **Width.** The page stays 640. The window can shrink to 900 and the sidebar takes 190 to 280, so the page area can be as narrow as 620. A demo hides when its row cannot fit it (`ViewThatFits`). Check the shots at 900 wide. Do not widen the page.
- **What plays it.** **Assumed**, from the owner's "how do you trigger it": (1) once when the row scrolls into view, (2) each time the setting changes, (3) when the demo is clicked, which replays it, (4) when the pointer comes onto it (**decided**, owner, 2026-12-10: "a demo plays when it is hovered"). A hover is ignored if the demo began playing less than 0.6 s ago, so a pointer on the edge does not restart it, and a page scrolled under a still pointer plays each demo once as it passes. No endless loop. **Unverified:** how this feels with a real pointer.
- **Page position** (owner, 2026-12-10). The Settings column, 640 wide, sits in the middle of the window, not at the left. The rows inside still read from the left edge of each card. With Reduce Motion on, a demo shows its final frame. There is no arrow or panel that opens.
- **How it is drawn.** No words, so the Settings budget of 80 does not change. Only shapes, key caps and the island's own tokens (`IslandShape`, `Ink`, `KeyCap`, `IslandMetrics`), on one shared stage: a small desktop with a wallpaper, a menu bar strip and a top edge. Pure SwiftUI shapes, because `ImageRenderer` cannot draw AppKit controls. Hidden from VoiceOver, because the row already says its label and value.
- **Monochrome. Decided** (owner, 2026-12-09: "not too colorful to fight with the other elements"). Every demo is gray, black and white: a gray wallpaper, gray dots for the window buttons, the island's own black. No hue in `Settings/Demos/`. The only color on the page is the system's own controls. Shared tones are in `DemoTone` (`DemoKit.swift`).
- **Empty project. Decided** (owner, 2026-12-09). A project with nothing saved shows the same kind of demo, drawn 2.4 times larger, above "Nothing saved yet." (`EmptyProjectDemo.swift`). No words, so the "library, empty project" budget does not change. It plays once when the project opens and again on a click, and shows its last frame with Reduce Motion. Four beats: the app you are in, the save shortcut's key caps press, the island opens (notch or pill, as Display says) with a picture and a note typing, then the project window shows the first card. It follows the live shortcut and the Display setting. **Unverified:** how it reads and moves in the real window, and the 2.4 scale.
- **Display Off. Decided** (owner, 2026-12-10). A fourth choice after Island. It is about hover only: hovering the notch or island opens no peek. The island is still drawn, as Automatic draws it (the screen decides notch or pill), and the save shortcut, the hot corner and a click still open it. It is a separate switch from the menu bar's Notch gestures, which also stops the click. Either one turns the peek off (`AppModel.hoverOpensPeek`). Choosing Off while the peek is up closes it. The row carries no sentence. The demo shows it: the pointer rests on the closed island and nothing opens, then the key caps press and the island opens with no pointer on it. VoiceOver reads `Words.displayOffHint`, which is never drawn. **Assumed:** the demo reads without a word. **Unverified:** the picture in motion (shots caught the resting frame and the pointer leaving, not the key-press frame), and that a person finds Off under Display and not under a hover setting.
- **Autohide. Decided** (owner, 2026-12-12: "on notchless screens the island should be hideable, by default, and show on hover at the very top middle, with a small hit box"). On a screen with no notch the idle pill is invisible until the pointer rests at the top middle. A Settings row "Autohide" (on by default) turns it off, and it is drawn only when the screen under the island has no notch. A notch is always there, so it never hides.
  - **Where.** A strip 80 pt wide and 4 pt tall, flush with the top edge and centred (`RevealGeometry`, the strip reaches 1 pt past the edge because a pointer on the edge is outside a rectangle's `contains`). It is narrower than the narrowest pill, so it cannot reach the menu bar items either side, and working in the menu bar never shows it.
  - **When.** The pointer rests in the strip for 0.3 s (`revealDwell`), so crossing the top edge on the way to a menu does not show it. Dragging with a button held never shows it. After the pointer leaves the island and the 8 pt margin around it, the island hides again after 0.6 s (`revealHideDelay`). The same pointer position does not show it twice: a hide needs the pointer to leave the strip first.
  - **What hides.** Only the idle collapsed pill, and only its drawing (opacity), so a save, the card, the panel, the peek, errors, the reminder and the selection look and work exactly as before. A hidden island ignores the mouse, so a click at the top middle never lands on an invisible pill. Whatever shows now clears the reveal, and afterwards the island hides again.
  - **Limit.** A hidden island is not a drop target, because it ignores the mouse. Show it first, or drop onto the Library. Display Off does not turn autohide off (it is about the peek). Notch gestures off hides it too, and the reveal strip is not watched, because resting the pointer there is a gesture (owner, 2026-12-12: "disabling notch/island gestures gets the island pill persist on display. I don't want that"). It used to stay drawn so it was never out of reach. The way back is the save shortcut, the hot corner and the menu bar icon, and the pill still shows for a save, an error or a reminder.
  - **Settings word budget.** The row's one word takes the last of 80. The hint for VoiceOver ("autoHideHint") is never drawn. Its demo has no words: a pill fades in when the pointer rests at the top middle and out when it leaves.
  - **Unverified.** How the strip, 0.3 s and 0.6 s feel on a real notchless display; that a global mouse-moved monitor sees the top edge over full-screen apps; that existing people on a notchless Mac are fine with the pill disappearing on upgrade (it is on by default, as asked).
- **Honest to the app.** Each demo reads the setting's current value through a pure function in `SettingsLogic`, so a demo cannot show what the app would not do. Display "Notch" on a Mac with no notch draws a notch-sized tab, as `IslandStyle.make` does. Hot corner dims the corners macOS has taken (`cornerStatuses`).
- **Not done.** No demo for the Reminder or Hot corner behaviour beyond a drawing of it. No sound. No demo in the Library or the project settings page.
- **Unverified.** How the demos look and move in the real window (shots are offscreen and cannot show Reduce Motion, dark mode or glass). That the Display demo is right on this Mac's real notch. Whether the control column reads well off the card's right edge. Whether seven taller rows make Settings feel long (it scrolls).

### 5.23 Feedback
**Decided** (owner, 2026-12-10): "Add a feedback form. I need to figure out how this can be sent to me. And also, the feedback link on index.html needs to have the same mechanism." Then: Formspree, free plan, form `xeakevwo`.
- **Where.** A "Feedback" card in Settings between Connections and About: a message box ("What should change?"), an email field ("Email for a reply, optional") and Send. No sentence under it. What Send does is its tooltip and spoken hint. The landing page opens the same form from its feedback link, with the same two fields and the same JSON body, labelled "Annote website" instead of "Annote app".
- **What is sent.** One POST of JSON, only when Send is pressed: `message`, `email` when given, `source`, and a subject line. Never an item, a project, a screenshot, a version or the save folder. The request refuses any address but the form's, keeps no cookies, and a failed send keeps the typed text. Send is off until something is typed, and while a send is out.
- **Network rule.** This is the third network call, after Figma and the update check, so `AGENTS.md` "Non-negotiables" and section 8 now name it. Words: budget 16 counted apart, like About (**assumed**).
- **Verified** from a shell on 2026-12-10: the exact body answers 200, a malformed email answers 422, and the form allows a browser post from `kyle-tran-quang.github.io`. **Unverified:** the free plan's 50 submissions a month (Formspree's published limit), what the plan does past it (Send would show the failure line), spam on a public endpoint (the landing form has a hidden trap field, the app has none), and a real send from the built app. The form address is in the repo and the page, so anyone can post to it.
- **Not done.** No attachment, no screenshot, no automatic reply, no copy of the message kept on the Mac.

### 5.24 Library: item page, minimal column and picture editor
**Decided** (owner, 2026-12-12, from two reference pictures): the item page's right column is minimal, and a pencil opens an editor that puts the picture on a premium backdrop.
- **The quiet column** (replaces the stacked header). The note is the title. Under it, rows of a grey label and a value: Date (the same stamp as the cards), Item (`#112 Frame`), Project (on All projects and on the page), then the source. "Captured" in the reference reads "Date" here, because the app never says "capture". The Figma link is one line, cut in the middle. Then the "Copy as prompt for agents" row, then bare icons with no button chrome: star, pencil, move to project, delete. Words that are drawn: the row labels and "Copy as prompt for agents".
- **Quieter still** (owner, 2026-12-15: the facts "can be smaller and match the size of the title ... As long as it doesn't compete attention with the notes content is okay"). Label and value are one size and one weight, 13 pt on the page and 12 pt in the side pane, and the note stays at 17 and 14, so a fact is never the loudest thing. **App and Size are no longer rows** (owner): an Image shows Date, Item, Project and Window, and a picture dropped in by hand shows its file name. The window title is kept (owner: "Windows info is alright"), on up to three lines. The app and the size are still in the item file and still in Copy's comment, because an agent needs both. Only the page got quieter. A check reads the rows and fails if either comes back.
- **Pencil.** Only on a Frame or Image whose picture is on disk. It saves a note being typed, then replaces the column with the editor. Clicking the note closes the editor, so the two never share the column.
- **The editor.** The page shows the picture on its backdrop, live, with a close icon at the top right. The column reads "Edit", then **Background** (eleven presets and one colour tile that opens the system colour panel), **Picture** (Padding, Corners, then Shadow, Softness, Distance, each 0 to 100), **Size** (Auto, 16:9, 4:3, 1:1, Custom with a width and height), Reset to default, the output size, then a black **Save** button (Command Return) and, beside it, a second black rounded button with a chevron (owner, 2026-12-15: Save to Downloads "can be a dropdown option from save", then the first chevron was "too small and hard to hit", needing "a hover state ... a big rounded button"). The chevron button is 56 pt wide and 46 pt tall like Save, 14 pt corners, and opens a menu whose one entry is **Save to Downloads**. It lightens while the pointer is over it, as Save does. One word is drawn on Save, so the text of two buttons can never differ in size. The first chevron was a `Menu` in the `.borderlessButton` style, which draws its label at the glyph's own size and ignores the frame, so a 40 pt frame was an 11 pt target. The button now uses the `.button` menu style, which keeps the label's frame, as the Library's Add button does. **Unverified in a real window:** that the whole shape takes the click and that the hover shows. Three attempts to test the hit area from a shell failed, because offscreen there is no accessibility tree and hit tests land on the hosting view, so only the drawn width is checked (at least 44 pt, measured from pixels). Back is the close icon, or Esc. The arrow keys belong to the sliders while it is open.
- **What Save does** (owner, 2026-12-15: "so that the modified layout/background gets saved as the pic in the note"). It puts the styled picture in the note and closes the editor, so the page, the cards, the Themes canvas, the island's note card and Copy image all show it. **The picture as it was saved is never changed.** The styled picture is a second file beside it, `images/<id>-edit-<8 hex>.png`, named in a new optional `edited` key of the item file (section 7). A new name each save, so a thumbnail cached for the last one can never be shown for this one, and the file it replaces goes to the Trash. The editor always starts from the saved picture, so styling again never stacks one backdrop on another. A small icon, "Use original picture" (a tooltip and a spoken name, no drawn word), shows only while the note has a styled picture. It takes the styled file to the Trash and the saved picture shows again. A failed write leaves the editor open and says "Annote could not put the picture in the note. Check that the save folder can be written, then try again." (20 words).
- **What Save to Downloads does.** Now an entry in Save's menu. A menu closes when a choice is made, so "Saved to Downloads" shows as a quiet line under the pill for two seconds. The save itself is unchanged: writes a new PNG at full size to `~/Downloads` as `Annote <number>.png`, then `Annote <number> 2.png` and so on. It never overwrites a file, and it never changes the item, its picture or the vault. It copies nothing to the clipboard. A folder that cannot be written shows "Annote could not save the picture. Check that the Downloads folder can be written, then try again." (17 words by the app's count). The two messages are kept apart, because they name different folders.
- **What follows the styled picture, and what does not** (**decision to confirm**). Shown everywhere a person looks: the item page, cards, thumbnails (including a project's chosen cover, which still stores the saved picture's path in project.json, so styling again needs no write there), Themes, the island's note card, Copy image. The saved picture is what the editor, **Copy's `Image:` line and Hand off** use. An agent reading a path gets the picture as it was captured, not a presentation. Move, delete, Undo and a move of the save folder carry both files. A project's Hand off folder copies the saved picture and writes the item file without `edited`.
- **The backdrops** (owner, 2026-12-15: the gradients "look kinda generic with colors way too vibrant ... anti-slop this"). The old set (Blush, Slate, Dusk, Cobalt, Aurora, Ember, Ink) was saturated: the three loudest stops had OKLCH chroma 0.15 to 0.23. The new set is eleven muted, tinted surfaces: **Mist, Paper, Sand, Clay, Sage, Fog, Graphite, Midnight, Forest, Umber, Black**. Each is a soft two-tone ramp with a quiet glow, and no stop is above chroma 0.075 (the largest is 0.060). A check fails if one is. Each carries its own **film grain** (mean-zero per pixel, so lightness does not move, only on the backdrop and drawn before the screenshot, so the screenshot stays clean) and a **shadow tinted from its own hue**, not black, which is what makes a picture sit on a surface and not float over a stock gradient. A backdrop saved by an older build by name (Blush, Slate, Dusk, Cobalt, Aurora, Ember, Ink) maps to its nearest new one (Clay, Graphite, Fog, Midnight, Midnight, Umber, Graphite), and an unknown name maps to Mist, so a kept look never breaks. The colours are written in OKLCH and ramps are mixed in OKLCH, not RGB, so a midpoint is not grey or muddy.
- **How the palette was chosen, and what was not done.** Ground: across the 382 gradients in the uiGradients set the median stop has chroma 0.126, and the 56 gradients whose every stop is at or under 0.085 are the restrained ones (re-measured 2026-12-15). Radix's tinted neutrals sit under 0.02. The new set sits between: tinted, never neutral grey and never neon. **I could not browse mockup and showcase tools or galleries** (web search is blocked in this environment, and a fallback hit a captcha), so the set is **derived from those two datasets and checked by eye on rendered images, not copied from what premium mockup tools ship.** `AnnoteChecks --shots-backdrops <folder>` draws every backdrop on a light and a dark screenshot, so the owner can judge them. Replacing a stop is one line in `PictureStyle.swift`.
- **Custom backgrounds** (owner, 2026-12-15: "a custom option to upload their own img ... and something to manage those custom uploads"). The Background grid ends with a dashed plus tile (spoken "Add a picture") that opens the system file panel for one image. The picture is read as a whole image first (a text file named .png is refused), converted to PNG, its long side held to 3000 px and never enlarged, and **copied**: the original is never moved or changed. It is then chosen as the backdrop and appears as a tile after the plus. The same picture twice is one background (found by its bytes). It is drawn cover-fit behind the screenshot, upright. **Managing them:** hover a tile for a small cross, or right-click it and choose Remove. Remove sends the file to the Trash, so a mistake is one step to undo in Finder, and if it was the one in use the look falls back to Mist. A picture that cannot be used says "Annote could not use that file. Choose an image file, and check that the save folder can be written." (19 words). The files live in `<save folder>/Custom backgrounds/` as `bg-<8 hex>.png`: one folder for all projects, with a space and capitals so no project folder can have that name, and it moves with the save folder (section 5.15). A look that names a file that is gone draws a plain ground, never an error.
- **Speed** (owner, 2026-12-15: "very laggy"). Measured in a release build on a 2880 x 1800 screenshot before changing anything: a drag of 94 slider values over 1.5 s put **0 pictures on screen**, because a finished picture was thrown away whenever a newer value had arrived and a draw (43 ms) always took longer than a slider event (16 ms). Now every finished picture is shown, and when values arrive faster than a sharp picture can be drawn the next ones are **drafts** (half size per side, about 9 ms), then one sharp picture follows when they stop. Same drag: **76 pictures**, the first 79 ms after the first change. The grain loop uses a table instead of floating point per pixel (9.4 to 5.6 ms, byte for byte the same output, checked against the plain version), and the eleven swatches are drawn once instead of on every slider tick. Not changed: the shadow (about 17 ms of a sharp picture) is Core Graphics' own blur, and replacing it risks a visible change. `AnnoteChecks --time-editor` prints these numbers (run it from a release build with `-Xswiftc -enable-testing`). **Unverified:** how it feels under a real mouse, and drafts on a very large or very small screen.
- **One drawing path.** The preview and the saved file are the same draw (`PictureRenderer`), the preview at a smaller scale. A picture is never scaled up: padding, corners and the shadow are fractions of the picture, so a setting looks the same on a small and a large one. One side of the file is held to 6144 px.
- **Kept.** The look (backdrop, sliders, size) is stored in `UserDefaults` (`pictureStyle`) so it is set once. Reset to default clears it. A damaged value gives the default.
- **Left out on purpose.** The reference's MP4, GIF, timeline and crop are for video. This version has no video (out of scope), so there is no format switch and no crop. Nothing is cropped, because Annote never edits the item's picture.
- **Words.** The editor shows 24 words or fewer at once (checked, with both Save buttons). Swatch names, the pencil, the colour tile, the plus tile, the cross on an added picture and "Use original picture" are tooltips and spoken names, not drawn words.
- **Permission.** Writing to Downloads can raise a system prompt, so `NSDownloadsFolderUsageDescription` is in `scripts/usage-strings.md` and the bundle. **Unverified:** whether macOS asks at all for an unsandboxed app.
- **Not verified by a person:** slider drag and key feel, the swatches and the colour panel in the real window, dark mode, how the backdrops look on real screenshots, a 6144 px render's time and memory, and the Downloads prompt. Pixels were read back in the checks (orientation, corners, shadow direction, backdrop colour, file size), not judged by eye beyond the offscreen shots. **Second pass, also not driven by a person:** the hover cross and the right-click Remove menu on an added tile, the file panel behind the plus tile, how the grain and the tinted shadow look on a real screenshot at 1:1 (looked at on two test screenshots in the offscreen contact sheet), and the editor closing after Save in the real window.

### 5.25 Updating from inside the app
**Decided** (owner, 2026-12-12): "update itself in the app instead of having to go to GitHub and then download the update". It replaces the old rule that the update check never installs.
- **Where.** The Updates row in Settings, About. Check for updates asks GitHub, as before. When a newer release has a zip the app can check, an **Update** button appears beside "Version X is available". It shows "Downloading", then "Version X is ready" with **Restart**. Restart swaps the new app in and opens it. If the install fails, the row says so and offers Update and Download.
- **Three presses, on purpose.** Check, Update, Restart. Nothing downloads until Update, and the app never quits until Restart, so an update cannot close the app while someone is typing. Before it quits, whatever is typed in the island is kept, as for a click away.
- **What is checked before anything is replaced.** The address is built from the repo and tag, never taken from the release. Redirects go only to GitHub's asset hosts over https. The file's size and SHA-256 must equal what GitHub's API lists for that asset (a release with no digest is not installed by the app). The zip must hold exactly Annote.app, with bundle id `com.annote.app`, the version the release names, newer than the running one, a signature `codesign --verify` accepts, and no quarantine flag. Any failure removes the download and leaves the running app untouched.
- **The swap.** A running app cannot replace itself, so a short shell script does it after the app has quit: it waits for the app to exit (60 s, then gives up and touches nothing), moves the old app aside, moves the new one in, puts the old one back if that fails, removes its working folder and opens the app.
- **Where it applies.** Only a copy in a writable folder that is not on a disk image and not translocated, with bundle id `com.annote.app`. Annote Trial never replaces itself. Everything else keeps the Download button.
- **Words.** Update, Downloading, Restart, Restarting, "Version X is ready", and one error ("Annote could not install the update. Download it instead, or try again."). Counted apart like About (assumed limit 24).
- **Limits, stated.** The digest and the version come from the same GitHub release as the zip, so this guards against a damaged or swapped file, not against the release itself being replaced. The app is signed ad hoc, so there is no certificate to pin. A new build is a new code identity to macOS, so Screen Recording and Accessibility may need granting again, as with a manual update.
- **Verified** from a shell on 2026-12-12 against the real release v1.2.0: the download follows GitHub's redirect, the size, hash and signature checks pass, the unpacked app is not quarantined, and the same version and a wrong hash are refused with nothing left behind. The swap script was run with real processes and a stand-in opener: the normal swap, an app that never quits, a swap that fails and rolls back, and a path with spaces and quotes. **Unverified:** the Update and Restart buttons in a running app, the real relaunch after a swap and whether macOS then opens the new app without a prompt (nothing was quarantined, so it should), and the first update from a build that has this feature to one newer. Builds before this one have no Update button, so the first install of a build with this feature is by hand.

## 6. Copy: the comment per item kind

Built by template from where the item lives and what it is. No model. The same item always gives the same text. It never reads the title, About, a star or the image choices (5.16, 5.17), so a rename does not change a comment. The item number leads. Notes are cut at 280 characters and quotes at 140, ending in "...". The full note stays in the app. Copy is a button, never a shortcut.

| Kind | Lines |
|---|---|
| Frame | `#112 Figma frame in {file}`, `Link:`, `Image:` (path), `Note:`, then the fixed line `Read this frame with the Figma MCP.` |
| Text | `#113 Text from {site}`, `Quote:` (cut at 140), `Note:` |
| Build | `#114 Claude session in {repo} on {branch}`, `Changed:` (files), `Note:` |
| Image | `#115 Screenshot of {app}, window "{window}" ({size})`, `Image:` (path), `Note:`. A dropped file uses its file name. |
| Note | `#116 Note: {note}` |

- `{file}` for a Frame comes from the link. **Unverified**: how much of the file name the link carries.
- The Frame template drops name, size and page if REST is dropped (5.4). It keeps them if REST is kept.
- The fixed line adds about 36 characters. `AGENTS.md` says tested worst cases stay under 560 characters. That figure is now wrong for Frame. Re-test and set a new cap.
- Quotes are untrusted web text. They go on a labelled `Quote:` line and the cap limits them. There is deliberately no warning line. **Open** (carried, section 10).
- Chat apps cannot open an image path. An agent that can read files can. The owner asked to paste the image and the note (5.17). Copy stays text only. "Copy image" and "Copy image and note" are separate choices on Frame and Image in the Library. **Open** (#25).

## 7. Data

Plain files are the source of truth. The in-memory index can always be rebuilt from disk. Local-first.

- Folder: `<save folder>/<project>/`. The user picks the save folder (5.15). The default `~/Annote` is **assumed**. The save folder path lives in macOS preferences, not in the vault.
- `items/<timestamp>-<slug>.md` with frontmatter `version, id, kind, title, created, note, props, image`, `starred` when true (5.17) and `edited` when the picture was styled and saved into the note (5.24). `images/<id>.png`, and `images/<id>-edit-<8 hex>.png` for a styled one. `<save folder>/Custom backgrounds/bg-<8 hex>.png` holds backgrounds a person added (5.24), outside any project. `summaries/<YYYY-Www>.md`. `project.json` (`version`, `name`, `about`, and `cover` when the user chose a thumbnail, see 5.18 and 5.19). `vault.json` in the save folder holds the next item number, outside any project.
- Longer notes (5.14) fit the existing `note` field. No format change. A rename (5.16) writes the existing `title`. No format change. No source may rewrite a title. A hand-added image is an Image item with `props.dropped` and no `app` or `window`.
- Themes and stories (5.13) need a place to live. A theme is a name plus item numbers. A story is a title plus an ordered list of section lines and item numbers. Proposed: `themes.md` and `stories/<slug>.md` in the project. **Not designed.** Both new files need the version field and a migration rule below. The conversation in Ask is never saved.
- Kinds this release: `Frame | Text | Build | Image | Note`. `Video` is the later phase. Changing the format needs a version field and a migration. **Assumed, one rule for 5.16 to 5.18 and 5.24.** An item file carrying `starred: true` is version 2. Unstarring writes it back as version 1, and a version 1 file reads as not starred. **An item file carrying `edited` is version 3, starred or not** (owner, 2026-12-15, the same way `starred` made version 2). Taking the edit away writes it back as 2 or 1. `edited` is read only from a version 3 file and only if it has exactly the shape `images/<id>-edit-<8 hex>.png`, so a hand-edited file cannot point outside the project (the same rule as a thumbnail's path). A build from before this change skips a version 3 file and never rewrites it, so it cannot drop the key and leave the styled picture behind. That is the cost: an older build does not list an item that was styled. Nothing is lost, and updating brings it back. `project.json` has its own counter, new keys are optional, and no migration is needed. Every writer reads the file, changes its keys and writes all keys back, so a rename never erases `about`. A file with a higher version than the build knows is listed and never rewritten.
- Deleting moves the item and its image to the macOS Trash, with Undo for 6 seconds. Items keep a stack of Undos and a project has its own slot (5.17, 5.18). Deleting a project moves its folder to the Trash after a confirm. Item numbers are never reused. **Assumed.** **Unverified limit:** the counter is in `vault.json`. If it is lost it is rebuilt from the items on disk, so a deleted highest number could be reissued (read, not run).

## 8. Permissions and platform

- macOS 14 or later. Swift, SwiftUI, AppKit for the panel. No third-party runtime dependencies without discussion.
- The island is a non-activating `NSPanel`. It never takes the keyboard unprompted. It takes it only when the user saves with the hotkey or clicks, and never from someone who typed in the last 2 seconds.
- Esc and `⌘Return` only apply while the island has the keyboard. Undo and Copy are buttons. The clipboard is read only in response to a hotkey. Annote writes the saved image to the clipboard only when the user clicks "Copy image" or "Copy image and note" (5.17), and never reads it. A screenshot started in the Library never reads the clipboard (5.16).
- Permissions. First run (5.11) asks for Screen Recording and Dictation (Speech Recognition and Microphone together) in one step, each when the person presses its Allow (owner, 2026-12-12). Accessibility (highlighted text) and Automation (browser address) are still asked at first use with one line of reason. There is no video recording in this version, so no permission is asked for one. Screen Recording is asked once per version of the app: a later save with no grant shows the island error and does not ask again. Grants are tied to the code signature.
- Screenshots and transcripts are sensitive. Every passive source is opt-in per project. Content is never logged.
- **Local model (Ask, theme suggestions).** Annote talks to a program on this Mac, at an address on this Mac. It never calls a remote model, ships a model or bundles a runtime. The rule "local-first, no network calls except Figma" is reworded to: "Annote makes no network calls except Figma and the local model on this Mac." This relaxes `AGENTS.md` ("No model calls in v1") and needs the owner's decision (section 10, #11). The model is used in the Library only, never when saving. Which notes reach the model is the privacy line: screenshots and transcripts are not sent. It runs when the user asks (Ask) and, since 2026-12-08, when the Themes view opens with a model ready (5.9). Both only in the Library, never when saving.
- **Model store.** Annote keeps no model files. The runtime holds them in one shared store and Annote reuses any model already installed (5.12). A model is never downloaded into the save folder or into an Annote folder. **Decided.**
- **Local model address.** Whether the sandbox-free app can reach it with no extra permission is **unverified**. If macOS asks for local network access, add it to the permissions list with one line of reason.
- Signing: free Personal Team certificate. License: MIT. Builds run on the developer's Mac. Annote is not distributed to other people. **Decided.**
- **Name check:** "Annote" has not been checked for an existing app or trademark.

## 9. Language and budgets

Plain words, short sentences. Say "save", not "capture". Tabs are Timeline, Summary. No em dashes, middots as separators, decorative symbols, emoji, exclamation marks, hype or filler. Errors say what is wrong and what to do, with no apology. Key hints name the key, in a key cap. **Decided.**

Word budgets, UI words only, user text excluded: collapsed 4, hover 22, note card 16, drag over 4, reminder 20, errors 12 to 20, panel title, tabs and footer together 24 or fewer. Counted with `/[A-Za-z0-9#'’]+/g`. Limits for the Library, Settings and menu are **assumed** in `designs/01-ux-direction.md` section 4.9. The new states (Add menu, Copy pull-down, Undo bar, delete alert, project settings page) have limits in 5.16 to 5.18, and the Projects pane limit of 45 goes. Each hover action is also a detail button and a VoiceOver action on the card.

Icons: the island has none, except the microphone and the project chevron, which are functional and appear in the owner's reference. Native windows may carry standard system icons where they earn their place. **Assumed.** The owner has not ruled on it. The four hover buttons (5.16) and the project settings toolbar icon (5.18) are such icons, each with a spoken name. **Assumed**, one counting rule: drawn words count toward a visible-at-once limit, and tooltips, spoken names and open menus do not.

## 10. Open decisions for the owner

| # | Decision | Recommendation |
|---|---|---|
| 1 | Keep the Figma REST API and token in this release? | Drop it. The MCP reads the frame. Annote supplies the link, picture and why. |
| 2 | What does Hand off do? | Write a folder and a prompt any agent can use, and let the user keep a list of apps to open. See 5.10 for the two open parts: "What's new" versus "This week", and whether opening an app counts as sending to an agent. |
| 3 | Are Themes made by hand, or grouped automatically? | **Decided** (owner, 2026-12-12): worked out automatically with fixed rules, no model. Not editable. See 5.9. |
| 4 | Does v1 have an Inbox, and what feeds it? | **Decided: cut** (owner, 2026-12-09). No source feeds it, and the owner did not know what it was for. |
| 5 | Keep or cut the inactivity reminder? | **Decided: keep, with a Settings row** (owner, 2026-12-09: "they can set it up for some habit forming in Settings"). Off by default. No Snooze. See 5.20. |
| 6 | Library beside Timeline, or replacing it? | Beside. They differ in scope. |
| 7 | A stale Figma link on the clipboard. | Show the attached file name in the note card. |
| 8 | Missing permission on a save. | Save nothing and say why, so the log holds only what the user meant. |
| 9 | Quote injection, and chat apps that cannot open an image path. | Quote injection: carried from `AGENTS.md`, leave as is. The image path: the owner asked to paste the image (5.17), see #25. |
| 10 | Does the note card follow the macOS theme or stay dark? | Stay dark. |
| 11 | Is a local model in this release? It reverses "no model calls in v1" in `AGENTS.md`. | Yes, as a Library-only option that never touches saving. Everything works without it. Annote calls only a program on this Mac. |
| 12 | Does Ask still match words when there is no model? | Yes, so the field is never dead. Cut it if Ask should be model-only. |
| 13 | How does the user get a model? | Guide, never download. Two steps: open the runtime's download page, copy one command. The runtime saves it to its one shared store, and Annote keeps no copy. The alternative is a button that makes the runtime download a model, which starts a multi-GB download. |
| 14 | What shape is Arrange? | One ordered list, a divider between the story and "Not placed", section headings of one line, no body text. See 5.13 for the shapes ruled out. |
| 15 | How far does Arrange go? Is it an output, and does a Summary sit in it? | Structure only. "Copy outline", and Hand off "Story". Items only. Writing stays in the later phase. |
| 16 | What does "connect MCPs to other coding agents" mean? | **Reading A, built** (owner, 2026-12-09: "a guide to connect with the Figma MCP and other MCPs as well"). A guide sheet in Settings. Annote never edits another app's files. B (Annote as an MCP server) later. See 5.21. |
| 17 | Does "annotation" include drawing on the image? | No. Text only. Drawing is its own tool and needs a second image per item. |
| 18 | When the save folder changes, what happens to saved files? | Offer "Move files" or "Leave them". Delete nothing. |
| 19 | Are theme suggestions in this release? | Yes, if the model is. Cut with it. |
| 20 | Which models does Annote suggest? | Three sizes of one family: `qwen3.5` at 2b, 4b (default) and 9b. Only the 4b was tested, once. Try the others before this is final. |
| 21 | What does Add, in the Library, add to? | A new item in the project on screen, dated now (5.16, reading a). Not dated to the hovered day, and not attached to the hovered item. |
| 22 | Does "timeline item" mean a card or a day entry? Should Copy use a renamed title? | A card. A day heading is editable by clicking it (owner, 2026-12-09, essential), and it edits the newest item's title, so nothing new is stored. Whether the name should instead stay with the day when a newer item is saved is **open**. Copy keeps ignoring titles. The owner's reference timeline titles each day entry, so this is the most visible decision here (5.16). |
| 23 | Hover buttons: icons with spoken names, or words? | Icons. Four text buttons do not fit a Medium card, and icons are system icons (9). Alternative: at most two text buttons on hover. |
| 24 | Do Copy image and the star also live on the panel row and the note card? | Library only for now. A menu from the non-activating panel is unverified (`designs/01` 5.4). |
| 25 | How does the image reach the clipboard? | A pull-down on Copy for Frame and Image: Copy (text, unchanged), Copy image, Copy image and note. Not one Copy that always writes both. The paste result in Claude Code, Figma and Slack is unverified. |
| 26 | What is a star for? | Finding the item again, through one Starred toggle in the Library toolbar. Feeds nothing else. Cut it if the owner has no use in mind. Alternative: a Starred choice under Hand off What to share. |
| 27 | Two deletes inside 6 seconds. | A stack: Undo restores the newest first. |
| 28 | The Library word limit, which the code list already fills (30 of 30). | A drawn Rename makes 31. Recommended: make Rename spoken only and keep the limit, so no setting moves. The alternative is a limit of 31 or more, set once for 5.16 to 5.18. |
| 29 | Drag the image out of the detail? | Not now. The owner asked to copy and paste. |
| 30 | What does "with guidelines" mean in the export? | Fixed vendor-neutral text at the top of `HANDOFF.md`, no field. The alternative is a text the user writes per project, which costs a field, three states and about 47 words. |
| 31 | Does Hand off also write a file named `AGENTS.md`? | No. Which agents read it is unverified, and writing into the user's repository is out. |
| 32 | How does Delete project work? | An alert naming the count, the folder to the Trash, its own Undo slot. Off on the only project. |
| 33 | Which project page rows stay? | Name, About, With a note, Hand off, Show project folder, Delete project. The Items row is the first to cut. |

More small assumptions, each cheap to flip, are in `designs/01-ux-direction.md` section 5.

## 11. What differs from `AGENTS.md` and the wireframe

| Topic | `AGENTS.md` or wireframe | This file |
|---|---|---|
| Menu bar | No settings link in the island | Adds a menu bar icon with a menu |
| Windows | Panel only | Adds the Library and Settings windows |
| Theme | Not stated | Island always dark. Native windows follow macOS |
| Record, Hand off, Themes | Out of v1 | Hand off and Themes in. Video later |
| Models | No model calls in v1 | Optional local model, Library only, for Ask and theme suggestions (open, #11). Copy still has none |
| Network | None except Figma | None except Figma, a program on this Mac (open, #11), the update check and its download on a button press (5.25), and feedback on a button press (5.23) |
| Library tools | None | Ask, About text, longer notes, add images, Arrange (assumed or open) |
| Case study | A case study is the Summaries, edited. Out of v1 | Arrange gives structure and an outline. Writing is still out |
| Settings | Not stated | Save folder, local model, agent setup |
| Search | Not stated | Becomes Ask |
| Triggers | No fourth trigger without a stated need | The Library can add a Note or Image and start a screenshot into the project on screen. Not a trigger (assumed, 5.16) |
| Icons | No decorative symbols | Four hover buttons and one toolbar icon, system icons with spoken names (open, #23) |
| Copy | A short comment, text only. "Nothing else" | Same, plus "Copy image" and "Copy image and note" on Frame and Image (open, #25) |
| Item file | `id, kind, title, created, note, props, image` | Adds `starred` (version 2 when true) and `edited` (version 3 when set, 5.24). Open, #26 |
| Project settings | Not stated | A page: name, About, Hand off, Show project folder, delete project (5.18) |
| Library rows | Rows carry no second button (`designs/01` 5c) | Cards carry a hover strip at two zoom stops (5.16) |
| Voice dictation | Absent | In |
| Note field | "Add a note" | "Add a note" (owner, 2026-12-12) |
| Saved the instant triggered | Always | Not for screenshots, which wait for the area |
| Figma | REST and token | Link from the clipboard plus a screenshot. REST open |
| Frame comment | Name, size, file, page, link, image, note | Adds a fixed line. Loses size and page if REST is dropped |
| Agent interaction | Copy only | Copy only, plus Hand off as a bundle of Copy (assumed) |
| Out of scope | Motion-frame video, iPhone, MCP server, case study, send to agent | Video moves to a later phase. The rest stay out |

## 12. Not verified

None of this has run on macOS.
- A non-activating panel can take the keyboard on save and hand it back cleanly. This decides the whole save flow. Fallback: "click the card to type".
- Notch geometry from `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea/RightArea`, on a notched and a non-notched display.
- A global mouse monitor sees the hot corner without extra permission, including over full-screen apps and on every display. The numeric hot corner values are from memory.
- Esc reaches the screenshot selection without Annote intercepting a key it should not.
- Window snap: that Annote can list windows, find the one under the pointer and outline it over other apps, including full-screen apps and every display.
- On-device speech recognition on the owner's Mac.
- A free certificate keeps Screen Recording and Accessibility grants across rebuilds.
- How much of the file name a Figma link carries. How a pasted link behaves when the agent has no Figma MCP.
- Local model: that this Mac's Ollama (the one runtime found installed, version 0.40.18, with one 4 GB model) answers questions about a project well enough, and that Annote can reach its address with no extra permission. One small test passed (5.12). It covered one model and ten short notes. The 2b and 9b sizes were not run. Hundreds of notes, an 8 GB Mac and the real quality of themes were not tested. How Annote learns the shared store's path was not checked. The other runtimes and the install steps for each were not checked.
- Dropping image files onto the Library window and converting them to PNG. Dragging a row across the Arrange divider and reordering from the keyboard.
- Library cards (5.16 to 5.18): a hover strip beside a card that is a button, in a lazy list, with focus and VoiceOver. Tab reaching the strip without Full Keyboard Access. The Library hiding for a screenshot and returning with its scroll and selection. The app in front after it hides. An alert from the Library window. The Hand off section at the end of the project settings page, with the About field still focused. Moving a project folder back out of the Trash. The prototype's `trasher` returning the Trash location.
- Copy image: what Claude Code, Figma, Slack or a chat app does with a clipboard that holds a PNG and text, and an image pasted into a Figma comment. Only an in-process read-back on a named pasteboard ran. Whether a clipboard manager keeps the image, and whether Universal Clipboard sends it.
- Code claims in 5.16 to 5.18 and the data section come from reading the Swift prototype in `Sources/`, which was not built or run. `PRD.md` line 3 and `HANDOVER.md` still say no code exists.
- A save folder picked in the picker, in Documents, Desktop or iCloud Drive, with no extra access. A synced folder with a file that has not downloaded.
- The Figma MCP config an agent needs. Not looked up in this PRD.
- A menu bar icon hidden behind the notch. A menu bar app with no Dock icon opening a window on launch.
- Settings demos (5.22): how they look and move in the real window, in dark mode and with Reduce Motion. That the Display demo matches this Mac's real notch. Whether the control column off the card's edge reads well.

## 13. How we will know it works

Only one measure is set, and it is the owner's rule: **saving takes under 2 seconds and one gesture.** No other target exists. Do not invent one. The owner sets them after the prototypes.

## 14. Order of work

1. Owner judges the prototypes in `designs/`. Decide section 10. Update `AGENTS.md` and `HANDOVER.md` to match.
2. Run the spike in `HANDOVER.md` (one file, throwaway): panel at the notch, hotkey, typing in the note field and returning the keyboard, the hot corner monitor. It settles section 12.
3. Project setup, then core (items, files, note card, Copy templates with tests), then sources, then the Library, Themes and Hand off.

The setup steps that need the owner (Xcode, signing identity, XcodeGen) are in `HANDOVER.md`.
