# Annote: UX direction for the high fidelity pass

Written 2026-12-08 by the UX agent. Design only. Nothing is built and no platform behaviour has been run on macOS. `AGENTS.md` wins wherever this file disagrees.

## How to read this file

- **known**: from `AGENTS.md`, `HANDOVER.md`, `designs/00-decisions-and-patterns.md`, the wireframe, or the owner's answers.
- **assumed**: my inference. A point with no label is assumed.
- **open**: the owner decides. The design works either way, and the file says what changes.
- **unverified**: a platform behaviour nobody has run.
- Word counts use `/[A-Za-z0-9#'’]+/g`. Key glyphs (⌃ ⌥ ⌘) do not count. A key's name does ("Space" is 1). `{project}`, `{title}` and `{action}` are text the user or macOS supplies. User text is not counted. macOS action names are.
- Existing hard budgets are from `AGENTS.md`. Every limit for a new surface is **assumed**.
- Button words are counted inside the island budgets, "Dismiss" included. That is the safe reading of the budget.
- Nouns, one each: **item**, **note**, **comment** (what Copy produces), **project**, **token**, **Annote folder** (never "vault"), **Library** (the window), **panel** (the island's open state).

## Answers at a glance

| Question | Answer | Label |
|---|---|---|
| A1 Where settings live | Menu bar icon, then a Settings window with two panes: General and Projects. No link in the island. Island error buttons may open it, like the wireframe's "Add token". | menu bar known, rest assumed |
| A2 First run and permissions | First run is one small window that names the first project. A permission is asked at first use. If a source needs one that is missing, nothing is saved, and one island message gives the reason and an Allow button. | assumed |
| A3 Projects | One is always active. "My project" exists after first run. New projects come from the switcher in the panel title. Rename is in Settings. No delete in v1. | one active, switcher in title, first at first run known; rest assumed |
| A4 Figma token | Settings, General, "Figma token". Kept in Keychain, checked when added. Figma file links are added per project in Settings, Projects. | assumed |
| A5 Empty, loading, partial | Section 3. | assumed |
| A6 Item actions | Panel row: "Add note" and "Copy" stay. Right-click adds "Edit note", "Open image", "Delete". The Library shows the same as buttons. Delete goes to the Trash with Undo for 6 seconds. | assumed |
| A7 Confirmations | No toast window. Inside the island, or on the button itself (3.9). | assumed |
| A8 Summary export | Copy only, for the week shown. | known |
| B1 Menu bar menu | Open Library, Settings, Pause saving or Resume saving, Quit Annote. 7 words. | assumed |
| B2 Launch window | The Library, a full window beside the panel's Timeline. Opens on launch unless open at login is on, and on reopening. | beside Timeline: assumed and open (5.1) |
| B3 Settings contents | Save shortcut, hot corner, style, open at login, Figma token, permissions status, and per project: name and sources. | assumed |
| B4 Project switcher | A "Projects" button beside the title. | assumed |

---

## 1. Users and goals

### Known
- Users are designers who save decisions (Figma frames, highlighted text, Claude Code sessions, screenshots) with one gesture and a one-line note on why, then roll them up into weekly updates.
- Goal: tell honest stories about their work without breaking flow. Saving takes under 2 seconds.
- Pain: work scatters across Figma, chats, notes and code, then gets rebuilt from memory.
- Agent use: paste a short comment into Claude Code, Cursor, a chat or a Figma comment.
- Owner answers: one active project, switched in the panel title. Settings on the menu bar. A window on launch with a library of previous notes and agent-context Copy. Dark only.

### Assumed
- The Library is for lookup ("why did we do that?") and for pulling a comment for an agent. The panel is for the current week.
- Designers have crowded menu bars. On a notched Mac the icon may end up behind the notch (**unverified**), so Settings needs a second way in.
- People switch project when the work changes, not many times a day.
- People sometimes share their screen, so one pause item earns its place.
- Most users have never made a Figma token. That step is the roughest in the product.

### Not known
How many projects or items a user has, how often they open the log, whether they use several displays. The files hold no research, and I have invented none.

---

## 2. Flow

### 2.1 Surfaces

| Surface | Purpose | Opens from |
|---|---|---|
| Island: collapsed, hover, note card, panel | Save, annotate, glance at this week | Hotkey, click, hot corner (**known**) |
| Menu bar menu | Library, Settings, pause, quit | Click the menu bar icon |
| Library window | Find older items, read in full, copy a comment | Launch, menu, "Open Library" in the panel |
| Settings window | Configure | Menu, Library button, island error buttons |
| First-run window | Name the first project | First launch only |

No new save trigger. The Library and Settings have no note field, because that would be a fourth trigger (**known** rule).

### 2.2 First run
1. The user opens Annote for the first time.
2. The app creates the Annote folder and one project, "My project", and makes it active. There is never a moment with no active project.
3. The first-run window opens. The name field holds "My project", selected. One line shows the save shortcut.
4. The user types a name, or not, and presses Return or "Save name". The window closes. Its own close button does the same.
5. The Library does not open. No permission is asked. Both wait for first use.
6. Alternative: if the shortcut could not be registered, the shortcut line gives way to the conflict message and "Choose shortcut", which opens Settings at the shortcut.

### 2.3 Later launches
1. Open at login is off (the default): the Library opens on every launch. The island appears collapsed.
2. Open at login is on: no window opens. Only the menu bar icon and the island appear.
3. Reopening the running app (Spotlight, Applications folder) opens the Library or brings it forward.
4. Pause never survives a quit. The app always starts resumed.

The rule keys off the setting, so it needs no way to tell a login launch from a manual one. Cost: with open at login on, starting the app by hand opens no window. "Open Library" is in the menu.

### 2.4 Save: changes to the approved flow
The approved flow stays. These are the only changes.
1. Paused: the hotkey is not registered, the hot corner is off, drops are not accepted, passive sources and the reminder stop.
2. Item written into the active project, then the note card opens as before.
3. The card's first line names the project: "Saved to {project}: {title}". A notch user's collapsed island shows no name, so this is where they see the save went to the right place.
4. If a permission the source needs is missing (Screen Recording for a screenshot, Accessibility for highlighted text), nothing is saved and the island shows the permission message at once. "Save first" holds for everything that can be saved, but a save that cannot read its source has nothing to write. The wireframe shows the permission error screen only and does not say what happens to the item, so this is **assumed and open** (5.2 question 10).
5. Automation is the exception. A Text item still saves, without its site. After the card closes, the island shows the Automation message once per launch.
6. A Frame or Image item whose picture is not on disk yet shows "Image pending" in its row until it arrives.
7. Screenshot: the hotkey starts an area selection and the island says "Drag an area. Esc cancels." The item is written when the drag ends, then the note card opens. Cancelling (Esc, or a click with no drag) saves nothing and shows nothing.
8. If the item cannot be written, no card opens. The island shows error 9.
9. With an Annote window in front, the hotkey treats it like any other app (a screenshot). No special case.

### 2.5 Create, switch and rename a project
1. The user clicks "Projects" beside the title in the panel.
2. The body lists the other projects and "New project". Esc closes the list first, and the panel on the next press.
3. Click a project: it becomes active at once, the list closes, the tab stays. The title shows the new name. The Inbox tab appears or goes with that project's Inbox. Text already typed in the panel note field stays in the field and is saved into whichever project is active when the user presses Return (**assumed**, see 5.3).
4. After a switch:
   - the hotkey saves into the new project;
   - the next note card says "Saved to {new project}: ...";
   - on the island style the collapsed pill shows the new name; on the notch style it shows only the count, as before.
   - There is no extra confirmation. The title is the confirmation.
5. "New project" turns into a name field with "Create" and "Cancel". Return or "Create" makes the project, makes it active and shows its empty Timeline. Esc or "Cancel" closes the field. A name already in use shows "That name is taken." and keeps the field.
6. Rename: Settings, Projects, pick the project, edit "Name". It saves on Return or when the field loses focus. Only the display name changes. The folder keeps its name, so paths in comments already pasted still work.
7. No delete in v1 (see 5.2).

### 2.6 Item actions
Edit a note:
1. Panel row: right-click, "Edit note". Library: "Edit note" in the detail. A row with no note has "Add note" already.
2. The note becomes a field holding the current text, cursor at the end.
3. Return saves. Esc cancels. Clicking away saves what is typed, as the note card does. An empty Return changes nothing (as the wireframe).

Delete:
1. Panel row: right-click, "Delete". Library: "Delete" in the detail.
2. The item file and its image move to the macOS Trash. No confirm dialog.
3. The row or detail becomes "Deleted #112." and "Undo" for 6 seconds. Undo moves the files back.
4. Item numbers are never reused. The note card's "Undo" does the same Trash move.

Open the saved image (Frame and Image only):
1. Panel row: right-click, "Open image". Library: "Open image".
2. The image opens in the default image app. If the file is gone, the row says "No image".

### 2.7 Library: find and copy
1. It opens (2.3). It shows the active project, newest first, grouped by week then day. The newest item is selected, so "launch, then Copy" is two actions.
2. To find something older: type in Search, or change the scope. Scope lists "All projects" and each project. The active one carries "Active".
3. Select an item. The detail shows the full note, its properties, the image if it has one, and the comment Copy will give.
4. "Copy" puts that comment on the clipboard. The button reads "Copied" for 2 seconds.
5. Other detail actions: "Edit note" or "Add note", "Open image", "Delete".
6. Closing the window leaves the app running in the menu bar.

Looking at another project in the Library does not make it active. Only the panel switches. Copy is a button only. The Library adds no shortcut, and the system's own Command C is left alone.

**Library versus Timeline (assumed).** One item row, one Copy function and one note editor serve both, so the list is built once.

| | Panel Timeline | Library |
|---|---|---|
| Scope | This week, active project | All weeks, active project or all projects |
| Find | Scroll | Search and scope |
| Read an item | The row: note, number, kind and title | Row plus a detail: full note, properties, image, the comment |
| Where Copy sits | On each row | One button in the detail, beside a preview of the exact comment |
| Takes the keyboard | Only on save or click (**known**) | Like any window |
| Opens | Click the island | Launch, menu, "Open Library" |

### 2.8 Settings
Rebind the save shortcut:
1. Menu, "Settings". General, "Save shortcut".
2. Click the field. It reads "Press a shortcut." Esc cancels.
3. The user presses keys. The shortcut is checked (inline messages, 4.8).
4. If it passes, it is live at once. The hover line and panel footer show the new keys.
5. "Use default" returns to `⌃⌥Space`. It shows only when the shortcut has changed.

Hot corner:
1. The choices are read from macOS when the window opens and each time it comes forward.
2. Free corners can be chosen. A taken corner is disabled and shows "macOS: {action}".
3. The choice is live at once. If the user later gives that corner a macOS action, the island shows the approved corner error and the picker goes back to Off.

Figma token:
1. General, "Figma token". The user pastes the token and presses "Add token".
2. "Checking" shows. On success the field becomes "Token saved" with "Replace token" and "Remove token". The token is never shown again.
3. On failure the message appears under the field and the pasted text stays.
4. "Get a token" opens Figma's token page in the browser. The exact page and the scopes needed are **unverified**.

Per-project sources (both off by default, **known**: opt-in per project):
1. Settings, Projects, pick a project.
2. Turn on "Figma". It needs a token first. Add one or more Figma file links. Each shows "Checking", then "Ready" or "Can't read this file".
3. Turn on "Claude Code". "Choose folder" adds a repo folder through macOS's own picker.
4. Each toggle carries one line saying what is read.

### 2.9 Summary
1. Panel, Summary shows the current week.
2. "Earlier" steps back one week. "Later" steps forward. **Known**: stepping back is decided. "Later" is disabled on the current week. "Earlier" is disabled at the earliest week with items.
3. "Copy" copies the Summary for the week shown, in the wireframe's format. The first line names that week ("Week 48, {project}").
4. A past week is built from the items as they are now, so later note edits show in it.

### 2.10 Pause and resume
1. Menu, "Pause saving". Section 2.4 step 1 applies. Reading continues.
2. The menu item becomes "Resume saving". The collapsed island says "Paused". The panel footer says "Saving is paused".
3. "Resume saving" undoes all of it. The collapsed island shows "Saving is on" for 2 seconds.

---

## 3. States

### 3.1 Menu bar menu
Two forms: resumed and paused. The label swap is the signal. No empty, loading or error state. The icon also needs a paused form (look is for `ui`). No key equivalents, no ellipsis (4.1).

### 3.2 First-run window
- Default: name selected, "Save name" enabled.
- Name emptied: "Save name" disabled, placeholder "Project name". No message.
- Shortcut error: the shortcut line is replaced by error 8's message and "Choose shortcut".
- Success: the window closes. No message.

### 3.3 Island: collapsed, hover, selection
| State | Content |
|---|---|
| Collapsed | Island style: project name, plus the Inbox count if any. Notch style: the count only. **known** |
| Collapsed, paused | "Paused" |
| Collapsed, confirmation | A short phrase for about 2 seconds, then back (3.9) |
| Hover | The **known** line, one per source ("saves the text you highlighted"). Paused: "Saving is paused. Resume from the menu bar. Click to open." |
| Selection | "Drag an area. Esc cancels." If Esc cannot reach the selection, or the rule on keys forbids it (5.4), the line becomes "Drag an area." (3 words). |

### 3.4 Note card
Typing, and "Click the note to type." are **known**. Only the first line changes. The card shows no image state, which would break its 16-word budget. Image state lives in rows.

### 3.5 Island errors
Numbers are mine. 6 and 7 are the wireframe's.

| # | When | What happens | Fix button |
|---|---|---|---|
| 1 | Screen Recording off, on a screenshot | Nothing saved | "Allow"; after a denial "Open System Settings" |
| 2 | Accessibility off, on highlighted text | Nothing saved | same |
| 3 | Automation off, on a browser page | Text item saved, no site. Once per launch, after the card closes | same |
| 4 | Figma, no token | Nothing saved | "Add token" opens Settings at the token |
| 5 | Figma, token rejected | Nothing saved | "Replace token" opens the same field |
| 6 | Nothing to save (existing) | | none |
| 7 | Corner taken (existing) | Corner off | "Open System Settings" |
| 8 | Shortcut used by another app, found when registering | Shortcut unchanged | "Choose shortcut" opens Settings |
| 9 | Item could not be written | Nothing saved | none |

"Allow" asks macOS the first time. After a denial the same button reads "Open System Settings" and opens the right pane. Whether a relaunch is needed after granting Screen Recording is **unverified**. If it is, "then save again" becomes "then reopen Annote".

No-connection error is left out on purpose. A hotkey save works offline. A Frame picture arrives later (3.7).

### 3.6 Panel, common
- Footer: the live shortcut and what it saves. Paused: "Saving is paused."
- Loading, while the index rebuilds from disk: "Loading". After 10 seconds: "Still loading. You can keep saving." Saving works because it writes to disk first.

### 3.7 Timeline (panel)
Scope: this week of the active project. Older items are in the Library. See 5.2 question 2.
- Empty, project has no items: "Nothing saved yet."
- Empty, this week only: "Nothing saved this week." and "Open Library".
- With items: rows as the wireframe, and "Open Library" after the list when older items exist.
- Row partial states: "No note" with "Add note". "Image pending" while a picture is on its way. "No image" when it failed or the file is gone.
- Editing: the note becomes a field with the placeholder "Add a note".
- Deleted: "Deleted #112." and "Undo" for 6 seconds.
- Success, Copy: the button reads "Copied" for 2 seconds.
- No connection, Frame picture not yet fetched: stays "Image pending". Annote retries when it is back online (Figma is the only allowed network call).

### 3.8 Summary (panel)
- Empty, current week: "Nothing saved this week." "Copy" disabled.
- Empty, past week: "Nothing saved that week." "Copy" disabled.
- Partial, items but no notes: "No notes yet." and the existing "No note: #111, #112". "Copy" disabled, because it would copy only numbers.
- With notes: Shipped, Decided, "No note:" line, "Copy".
- Edges: "Later" disabled on the current week. "Earlier" disabled at the earliest week with items.
- Success: "Copied" on the button for 2 seconds.

### 3.9 Confirmations, no second window
1. **The note card is the confirmation of a save.** Nothing else shows while it is open.
2. **Actions that close the island** (Return, Esc, hotkey again, click away, close panel) show a short phrase in the collapsed island for about 2 seconds. It takes no keys. Four words at most, the collapsed budget (4.4). On the notch, the width this needs is for `ui` to settle.
3. **Actions inside an open surface** (Copy in the panel, Summary or Library) change the button's own label to "Copied" for 2 seconds, under the user's pointer.
4. **Delete** replaces the row or detail with "Deleted #112." and "Undo" for 6 seconds.
5. **Window controls** (token added, name saved) show a short line beside the control.
6. Errors keep their own states and never use these.

### 3.10 Project switcher
- Closed: the title and "Projects".
- Open: the other projects, then "New project". With one project, the list holds only "New project".
- Creating: field with the placeholder "Project name", "Create", "Cancel". "Create" is disabled while the field is empty.
- Error: "That name is taken."
- Success: the title changes. Nothing else.

### 3.11 Inbox (panel) **open**
The tab and the count exist only when the Inbox has items (**known**).
- Figma poll running: "Checking Figma" in the Inbox header, and beside the Figma toggle in Settings.
- Idle: "Checked 4 minutes ago".
- Poll failing: "Can't reach Figma. Trying again." A passive failure is a status line, never an error card.
- With the Inbox empty there is no tab, so the poll shows only in Settings, Projects.

### 3.12 Library
| State | What shows |
|---|---|
| Loading | "Loading". After 10 seconds: "Still loading. You can keep saving." |
| Empty | "Nothing saved yet." and the shortcut line |
| Search, no match | "Nothing matches your search." |
| No item selected | "Select an item." |
| Normal | List, detail, comment preview |
| No note | "No note" with "Add note" |
| Picture | "Image pending", or "No image". A Frame has "Try again", a screenshot cannot be retaken. |
| Text saved without Automation | The Site line is absent. The comment reads "Text from a web page", as the template does. |
| Item file unreadable | "Can't read this file." and "Show in Finder". The file is never touched. |
| Folder unreadable | "Can't read your Annote folder. Check that it exists." and "Try again" |
| Success | "Copied" on the button. "Deleted #112." and "Undo" in place. |

### 3.13 Settings
| Control | States |
|---|---|
| Save shortcut | Default. Recording ("Press a shortcut."). Error: needs a modifier, macOS uses it, another app uses it. Success: the new keys show. |
| Hot corner | Off by default. Free corners selectable. Taken corners disabled with "macOS: {action}". All four taken: "macOS uses all four corners." and "Open System Settings". Read failed: picker disabled, with the reason. |
| Style | Automatic, Notch, Island. |
| Open at login | Off or on. |
| Figma token | Empty. Checking (after 10 seconds: "Still checking." and "Cancel"). Saved. Rejected. No connection. |
| Permissions | Screen Recording and Accessibility: On or Off, live. Automation has no status (macOS grants it per browser), so it shows the reason and "Open System Settings". |
| Project name | Default. Error "That name is taken." |
| Project sources | Off. On with no token ("Add a Figma token first."). Link: Checking, Ready, Can't read this file. Poll status as 3.11. |

---

## 4. Copy

Counts sit next to each string. Quoted strings are the exact text.

### 4.1 Menu bar menu. Limit 10, actual 7.

| Item | Label | Words |
|---|---|---|
| Opens the Library | Open Library | 2 |
| Opens Settings | Settings | 1 |
| Pause | Pause saving | 2 |
| Resume (replaces Pause while paused) | Resume saving | 2 |
| Quit | Quit Annote | 2 |

Groups (macOS draws the separators): Open Library, Settings. Then pause or resume. Then Quit.

**What is in and what is out.** In: Quit (a menu bar app needs one), Pause (see 5.2 question 3), Open Library (the Library can be closed with no other way back), Settings. Out, because each would need a reason that does not exist yet: About, Check for updates (no distribution, **known**), a project list (the switcher lives in the panel title, **known**), a hot corner submenu (Settings owns it), Open panel (the island and the hotkey already do).

**Banned symbols and native menus (assumed).**
- Key glyphs: `AGENTS.md` bans decorative marks (✓ ✕ ● ○ ＋ ▾), em dashes and middots as separators. ⌘ ⌃ ⌥ already appear in key caps in the approved wireframe, so a glyph macOS draws is not a decoration, and there is no conflict by the letter. The menu needs none anyway: it works only while open, and every item is one click. So no item gets a key equivalent, and no glyph shows.
- Ellipsis: not on the banned list. macOS convention writes "Settings…". `AGENTS.md` uses "..." only as the cut mark in comments. I leave it off. "Settings" is one word, and a check for "..." cannot trip on it.
- If the owner wants the native look, add one "…" to "Settings" and record it as the only exception. Nothing else changes.
- If the app has a Dock icon or an app menu, macOS adds its own "Settings…" and "Quit" there with their key glyphs. That is system chrome, not ours. Whether the app has a Dock icon is unspecified. I assume none (menu bar app).

### 4.2 First-run window. Limit 14, actual 11 (13 with the placeholder).

| Element | String | Words |
|---|---|---|
| Heading | Name your project | 3 |
| Field, prefilled | My project | editable default, not counted |
| Field placeholder when emptied | Project name | 2 |
| Shortcut line | `⌃⌥Space` saves what you're looking at. | 6 |
| Button | Save name | 2 |

Shortcut-conflict variant. Limit 22, actual 21: heading 3, error 8's message 14, "Choose shortcut" 2, "Save name" 2.

### 4.3 Island: collapsed, hover, selection, note card

| Element | String | Words | Budget |
|---|---|---|---|
| Collapsed, paused | Paused | 1 | 4 |
| Hover, paused | Saving is paused. Resume from the menu bar. Click to open. | 11 | 22 |
| Selection | Drag an area. Esc cancels. | 5 | 6, assumed |
| Note card, first line | Saved to {project}: {title} | 2 | |
| Note card, buttons | Copy, Undo | 2 | |
| Note card, field | Add a note | 3 | |
| Note card, keys | `Return` save, `⌘Return` save and copy, `Esc` skip | 8 | |
| Note card, total | | 15 | 16 |
| Note card, no keyboard (keys replaced by "Click the note to type.") | | 12 | 16 |

The wireframe's card counts 14 with "Saved:". "to {project}" costs 1 word. If the owner wants no project name, revert to "Saved: {title}".

### 4.4 Island: confirmations. Limit 4 (collapsed budget, **known**).

| String | Words |
|---|---|
| Saved | 1 |
| Saved with your note | 4 |
| Saved and copied | 3 |
| Copied | 1 |
| Note saved | 2 |
| Deleted | 1 |
| Saving is on | 3 |
| Added to Inbox (open) | 3 |
| Snoozed for 1 hour (open) | 4 |

### 4.5 Island: errors. Band 12 to 20 including buttons. "Dismiss" is 1.

| # | Message | Words | Buttons | Total |
|---|---|---|---|---|
| 1 | Screen Recording is off, so Annote can't save screenshots. Allow it, then save again. | 14 | Allow, Dismiss. After a denial: Open System Settings, Dismiss | 16, 18 |
| 2 | Accessibility is off, so Annote can't read highlighted text. Allow it, then save again. | 14 | same | 16, 18 |
| 3 | Saved without the page address. Automation is off. Allow it for next time. | 13 | Allow, Dismiss. After a denial: Open System Settings, Dismiss | 15, 17 |
| 4 | Can't read this Figma file. Annote needs a token. | 9 | Add token, Dismiss | 12 |
| 5 | Figma rejected the token, so Annote can't read this file. Replace the token. | 13 | Replace token, Dismiss | 16 |
| 6 | Nothing to save. Copy a Figma frame link first. (existing) | 9 | Dismiss | 10 |
| 7 | Bottom left now runs Mission Control in macOS. Annote's corner is off. (existing) | 12 | Open System Settings, Dismiss | 16 |
| 8 | Another app already uses this shortcut, so Annote can't save with it. Choose another. | 14 | Choose shortcut, Dismiss | 17 |
| 9 | Can't write to your Annote folder. Check the disk and the folder, then save again. | 15 | Dismiss | 16 |

- Error 3 is shorter than 1 and 2 on purpose. The item is already saved, so the message only says what is missing and offers the fix.
- Errors 6 and 7 are unchanged from the wireframe. Error 6's 10 words sits under the 12 floor, as it already does. Error 7's "Mission Control" varies. The longest macOS action name is 3 words, giving a total of 17.
- Errors 1 and 2 are longer than the wireframe's "Screen recording is off." (4 words). The longer text says what is lost and the fix, as the Language rule asks.

### 4.6 Panel. Chrome limit 24 (**known**), actual 17 (20 with the note field).

| Element | String | Words |
|---|---|---|
| Title | {project} | 0 |
| Switcher button | Projects | 1 |
| Tabs, worst case | Inbox 3, Timeline, Summary | 4 |
| Note field | Add a note | 3 |
| Footer, worst case | `Space` saves the Figma frame you copied a link to. `Esc` close | 12 |
| Total, with the note field | | 20 |
| Total, title, tabs and footer only (the budgeted parts) | | 17 |
| Footer, paused | Saving is paused. `Esc` close | 5 |

**Switcher. Limit 8, assumed.**

| State | Strings | Words |
|---|---|---|
| List | New project | 2 |
| Creating | Project name (placeholder), Create, Cancel | 4 |
| Creating, name taken | Create, Cancel, That name is taken. (placeholder is hidden once typed) | 6 |
| Worst case, placeholder and error both shown | | 8 |

**Timeline body, new words. Limit 6 per empty state or row, actual 6.**
"Nothing saved yet." 3. "Nothing saved this week." 4. "Open Library" 2. "Image pending" 2. "No image" 2. "Deleted #112." 2. "Undo" 1. The worst empty state is "Nothing saved this week." with "Open Library": 6. Rows repeat, so the limit is per row.

**Summary body, new words. Limit 10, actual 9.**
"Week 49" 2. "Earlier" 1. "Later" 1. "Nothing saved this week." 4. "Nothing saved that week." 4. "Copy" 1. The worst screen is the label, both step buttons, the empty line and Copy: 9. The existing "No notes yet." and "No note: #111" are unchanged.

**Inbox status line. Limit 6.** "Checking Figma" 2. "Checked 4 minutes ago" 4. "Can't reach Figma. Trying again." 5.

**Loading. Limit 8.** "Loading" 1. "Still loading. You can keep saving." 6.

### 4.7 Library window. Limit 30 words visible at once, assumed. Actual 23.

Item numbers, kind names, titles, notes, dates and project names are data and are not counted, as in the wireframe's rows.

| Element | String | Words |
|---|---|---|
| Window title | Library | 1 |
| Button | Settings | 1 |
| Search placeholder | Search | 1 |
| Scope entry | All projects | 2 |
| Marker on the active project | Active | 1 |
| Week header | Week 49 | 2 |
| Row, no note | No note, Add note | 4 |
| Detail label | Comment | 1 |
| Detail buttons | Edit note, Open image, Delete, Copy | 6 |
| Detail property labels, Frame (the most) | File, Page, Size, Link | 4 |
| Total | | 23 |

Property labels follow the template: Frame has File, Page, Size, Link. Build has Repo, Branch, Changed. Text has Site, Quote. Image has App, Window, Size. A Note has none.

| State | String | Words |
|---|---|---|
| Empty (limit 10) | Nothing saved yet. `⌃⌥Space` saves what you're looking at. | 9 |
| No match | Nothing matches your search. | 4 |
| Nothing selected | Select an item. | 3 |
| Slow load | Still loading. You can keep saving. | 6 |
| Picture | Image pending. No image. Try again. | 2, 2, 2 |
| Unreadable item | Can't read this file. Show in Finder | 4, 3 |
| Folder error (limit 20) | Can't read your Annote folder. Check that it exists. Try again | 9, 2 |
| Success | Copied. Deleted #112. Undo | 1; 2, 1 |

**The comment preview is the output of the wireframe's `comment()`, byte for byte.** One function builds both the preview and the clipboard text, so they cannot differ. For item 112, with the wireframe's fake data:

```
#112 Figma frame "Onboarding / Step 2" (390×844) in Onboarding, page Flows
Link: figma.com/design/EXAMPLE/Onboarding?node-id=1-2
Image: ~/Annote/Onboarding-redesign/images/112.png
Note: Moved the button above the fold because users missed it on mobile.
```

### 4.8 Settings window

**General pane. Limit 80, assumed. Steady state is 56 (one taken corner, token not yet added, Screen Recording and Accessibility on, Reminders left out, "Use default" and the Allow buttons hidden). Worst case with "Use default" and one Allow button showing is 59. Transient messages ("Press a shortcut.", inline messages, "Still checking.") are counted under their own limits.**

| Group | Element | String | Words |
|---|---|---|---|
| Saving | Heading | Saving | 1 |
| | Shortcut label | Save shortcut | 2 |
| | While recording | Press a shortcut. | 3 |
| | Reset | Use default | 2 |
| | Corner label | Hot corner | 2 |
| | Corner options | Off, Top left, Top right, Bottom left, Bottom right | 1, 2, 2, 2, 2 |
| | Taken-corner note | macOS: {action}, for example "macOS: Quick Note" | 3 to 4 |
| | Style | Style, Automatic, Notch, Island | 4 |
| | Login | Open at login | 3 |
| | Reminders (open, not included in the counts) | Left out on purpose. If kept, ship it on, with Snooze on the reminder and Pause stopping it. If the owner wants a switch, the label is "Reminders" (1 word). | 0 or 1 |
| Figma | Heading | Figma | 1 |
| | Label | Figma token | 2 |
| | Placeholder | Paste token | 2 |
| | Buttons | Add token, Get a token | 2, 3 |
| | After adding | Token saved, Replace token, Remove token | 2, 2, 2 |
| | Checking | Checking. After 10 seconds: Still checking. Cancel | 1; 2, 1 |
| Permissions | Heading | Permissions | 1 |
| | Rows | Screen Recording, Accessibility, Automation | 2, 1, 1 |
| | Status | On, Off | 1 each |
| | Reasons | Saves screenshots. Reads highlighted text. Reads the page address in your browser. | 2, 3, 7 |
| | Buttons | Allow, Open System Settings | 1, 3 |

"Use default" shows only after a change. Messages below are counted under their own limit.

**Inline messages. Limit 12, assumed. Longest is 12.** ("macOS uses this shortcut for {action}" is 7 plus the action's words, so an action of 6 words or more would break the limit. The longest macOS action name I know is 3 words.)

| When | String | Words |
|---|---|---|
| No modifier | Add Control, Option or Command. | 5 |
| macOS uses it | macOS uses this shortcut for {action}. Choose another. | 7 plus the action (10 with a 3-word action) |
| Another app uses it | Another app already uses this shortcut. Choose another. | 8 |
| All corners taken | macOS uses all four corners. | 5 |
| Corner list unreadable | Can't read your macOS Hot Corners, so the hot corner stays off. | 12 |
| Token rejected | Figma rejected this token. Check it and paste again. | 9 |
| No connection | No connection. Check your network, then try again. | 8 |

**Where a hotkey conflict message lives (HANDOVER open item 4, assumed).** Under the shortcut field in Settings, the pane the user is already working in. The island shows a conflict only as error 8, at launch or first run, when the shortcut was found taken while registering. How a conflict is found: the shortcut is checked against the system shortcuts macOS lists, and by registering it and seeing whether it is refused. The second check is **unverified**. An app that listens without registering cannot be detected at all. A shortcut needs at least one modifier.

**Projects pane. Limit 45, assumed. Actual 40.**

| Element | String | Words |
|---|---|---|
| Marker on the active project | Active | 1 |
| Name label | Name | 1 |
| Name error | That name is taken. | 4 (transient) |
| Figma toggle | Figma | 1 |
| Figma consent | Checks the Figma files you add for changes. | 8 |
| Status | Checked 4 minutes ago | 4 |
| Link placeholder | Paste a file link | 4 |
| Link buttons and status | Add link, Remove, Ready | 2, 1, 1 |
| Claude Code toggle | Claude Code | 2 |
| Claude Code consent | Reads Claude Code sessions in the folders you choose. | 9 |
| Folder buttons | Choose folder, Remove | 2, 1 |
| Folder row | Show in Finder | 3 |
| Total, steady | | 40 |

Transient messages, outside the total: "That isn't a Figma file link." 6. "Can't read this file." 4. "Add a Figma token first." 5, with "Add token" 2. "Checking" 1. "Can't reach Figma. Trying again." 5.

**System prompt text we write.** Only Automation has one (the app's usage description): "Annote reads the page address so it can save it with highlighted text." 13 words, limit 14, assumed. That macOS shows this string in its prompt is general knowledge, **unverified**. macOS writes the Screen Recording and Accessibility prompts.

### 4.9 Limits at a glance (all assumed unless marked known)

| Surface or state | Limit | Actual |
|---|---|---|
| Menu bar menu | 10 | 7 |
| First-run window | 14 | 11 to 13 |
| First-run, shortcut error | 22 | 21 |
| Island confirmation | 4 (known) | 4 |
| Island selection | 6 | 5 |
| Island errors | 12 to 20 (known) | new ones 12 to 18 (4.5) |
| Panel chrome | 24 (known) | 17 (20 with the note field) |
| Project switcher | 8 | 8 |
| Timeline body, new words | 6 | 6 |
| Summary body, new words | 10 | 9 |
| Inbox status line | 6 | 5 |
| Slow load | 8 | 6 |
| Library, visible at once | 30 | 23 |
| Library empty | 10 | 9 |
| Library errors | 20 | 11 |
| Settings, General | 80 | 56 steady, 59 worst |
| Settings, Projects | 45 | 40 |
| Settings, inline message | 12 | 12 |
| Automation usage string | 14 | 13 |

---

## 5. Open questions

### 5.1 The five open items. Not resolved. Each is built so either answer is cheap.

| # | Item | How the design stays neutral | If the owner decides the other way |
|---|---|---|---|
| 1 | Inbox in v1, and what feeds it | All Inbox pieces sit in five places: the tab, the count on the collapsed island, "Added to Inbox", the Inbox status line, and the Sources toggles in Projects. The Library never lists Inbox items. | Cut it: remove those five. Figma polling and Claude Code folders then lose their destination, so the Sources group goes too. The Figma token stays, because a hotkey Frame save needs it for the picture. |
| 2 | Keep or cut the reminder | One island state. No Settings row, because `AGENTS.md` says to default rather than add a setting. Pause stops it and its own Snooze button quiets it. | Cut it: remove the state and "Snoozed for 1 hour". Nothing else moves. If the owner wants a switch, add one "Reminders" row to General. |
| 3 | Chat apps cannot open an image path | One Copy button per item per surface. No second button. The Library preview shows text only. | If Copy also puts the image on the clipboard, the same button does it. No layout change. |
| 4 | Quote injection | No warning line anywhere. The preview shows the `Quote:` line as the template builds it. | A warning changes `comment()` once. The preview, the panel and the clipboard follow. |
| 5 | Conflicts the owner's answers create | Below. | Below. |

**5a. A menu bar icon is a second surface.** Designed as the owner said, holding settings. Not a settings link in the island. If the owner decides against it: Settings and Pause need another door. The Library's "Settings" button already gives Settings a second way in, and Pause could move into Settings. Cost: low.

**5b. The Library sits beside Timeline, as a full window. Assumed and open.** To avoid building one list twice, both use one item row, one Copy function and one note editor. They differ in scope. The panel shows this week of the active project. The Library shows all weeks and all projects, with search and a detail. If the Library replaces Timeline: the panel keeps Inbox and Summary, and "Add note" for an old item moves to the Library. If it is not a full window, the detail needs its own pane. Cost: medium.

**5c. More places for the same Copy button.** Same templates only. An item has one Copy button per surface: the note card, the panel row, the Library detail. The Library list rows have none, so the list holds no second button. Cost: one extra click (select, then Copy). The preview, the clipboard and the panel must always agree. Add a test for that.

**5d. Dark only versus native macOS.** The prototype forces the dark appearance. That is a note for `ui`.

### 5.2 Questions that change the flow, each with my best assumption

1. **When does the Library open?** Assumed: every launch unless open at login is on, and on reopening. Alternatives: first run only, or menu only.
2. **Does Timeline show only this week?** Assumed: yes. **This changes the wireframe**, whose Timeline has no scope (its fake data all falls in one week, so nothing visible changes). I added the scope so the Library is not the same list. If Timeline stays a full history, the Library is only a bigger Timeline with search and a detail.
3. **Keep "Pause saving"?** Assumed: keep. It is one item and one word on the island, and it protects screen sharing. Cutting it removes the menu item, "Paused", "Saving is paused" and "Saving is on".
4. **Open at login default?** Assumed: off, set in Settings. macOS may notify when an app adds itself as a login item (**unverified**). Cost: after a restart the hotkey does nothing until the app is opened, and the Library then opens. Alternative: ask once in the first-run window.
5. **Delete.** Assumed: items go to the Trash with Undo. No delete or archive for projects in v1. A project is removed in Finder ("Show in Finder" in Settings, Projects). Alternative: "Delete project" in the Projects pane.
6. **Several displays.** Assumed: the island shows on the main display only, and its style follows that display. `AGENTS.md` does not say.
7. **The wireframe's `⌃⌥⇧Space` (screenshot) and `⌃⌥Return` (panel).** They are review controls, not in `AGENTS.md`. Assumed: not product. Each would be a new trigger, which `AGENTS.md` forbids without a stated need.
8. **Item numbers across projects.** The Library's "All projects" scope needs `#112` to name one item everywhere. Assumed: numbers are unique across projects. If they restart per project, comments and the Library list need the project name too, which changes the template. This touches the data format.
9. **Dock icon.** Assumed: none, menu bar app only.
10. **A save with a missing permission or Figma token.** This touches "save first", so it is a flow question. Assumed: nothing is saved, the island gives the reason and a fix button (errors 1, 2, 4 and 5). Cost: the user's first screenshot attempt makes no item. Alternative: save a Note item in its place. That keeps "save first" literal, but it fills the log with items that are not what the user meant. A third option, asking for every permission at first run, breaks "request at first use" (**known**). If the owner picks the Note item, the messages change to "Saved as a note. Screen Recording is off. Allow it for next time." and the flow is otherwise the same.

### 5.3 Smaller assumptions, cheap to flip
- Viewing a project in the Library does not make it active.
- Text typed in the panel note field survives a project switch and is saved into the project active at Return. The alternative is to save it into the old project at the switch, as closing the panel does.
- Rename changes the name, not the folder.
- Past weeks recompute from current items.
- Copy stays enabled on a Frame whose picture has not arrived. A paste a moment later may point at a file not yet on disk. If that matters, disable Copy until the picture is there, and `⌘Return` waits too.
- "Settings" is also a button in the Library, as a way in when the menu bar icon is hidden.

### 5.4 Not verified. Keep visible in the prototype notes.
- A non-activating panel can take the keyboard on save and hand it back cleanly (already in `AGENTS.md`).
- Right-click menus work on a non-activating panel. If not, the Library already holds Edit note, Open image and Delete as buttons, and the panel row needs them added.
- Esc reaches the screenshot selection. This is also a rule question. `AGENTS.md` says that while the user's app has the keyboard, only the global hotkeys are ours and nothing else is intercepted. If the selection is Annote's own overlay, it has the keyboard legitimately. If not, remove "Esc cancels" from the island and let a click with no drag cancel.
- Registering a shortcut fails when another app holds it, and which system shortcuts macOS lets us read.
- Whether Screen Recording needs a relaunch after it is granted. The macOS pane names change between versions. The copy may need to read the system's name.
- Figma: how long a token lives, which scopes it needs, and whether the API separates a rejected token from a file that is not shared.
- A menu bar icon can be hidden behind the notch.
- Putting an app in login items may need approval in System Settings.
- A menu bar app with no Dock icon can open a window on launch.
- The Trash move works for every project folder location.

### 5.5 Notes for `ui`, content only
- Show both menu forms, the first-run window, and the Library at three moments: loading, first open with the newest item selected, empty.
- Show each island error as its own state, and the collapsed island with each confirmation phrase.
- Fake data only. Never real transcripts or real Figma content.
- Do not draw macOS system dialogs (permission prompts, folder picker, Trash). Use a plain labelled placeholder.
- No toast. No marks that stand in for words.
