# Annote: decisions, feedback and UX patterns

Compiled 2026-12-08 for the high fidelity design pass. Sources: the three earlier chats (2026-12-07 to 2026-12-08), `AGENTS.md`, `HANDOVER.md`, `wireframes/index.html` and `wireframes/app.js`. Where this file and `AGENTS.md` disagree, `AGENTS.md` wins and this file is wrong, except for the owner's answers in section 9. Those are newer than `AGENTS.md` and override it and the wireframe in the prototypes. `AGENTS.md` gets updated after the owner has judged the prototypes.

Status: design only. No Swift code exists. A prototype proves how it looks and reads. It does not prove the platform behaviour (see section 6).

## 1. Your feedback, in order

Several messages were dictated. Two readings were stated back to you in the earlier chat and you did not correct them, so they are treated as confirmed. They are marked "read as".

| # | You said | What changed |
|---|---|---|
| 1 | Native, lightweight macOS app on the dynamic island for notes, design decisions, screenshots and artifacts. Principles: effortless, simple, context for AI agents as annotations. Pain: artifacts scatter across Figma, chats, notes and code, then get rebuilt from memory. Insights you raised: synthesis is the hard part, people resist manual capture the way autosave beat manual save, and weekly stakeholder updates may be a stronger use case than occasional decks. | The thesis in `AGENTS.md`: autosave beats manual capture, the unit is a decision, synthesis is the hard part, agents need context not a workflow. |
| 2 | The flow should be a keyboard shortcut or a click on the notch or island. Draft a low-fi wireframe first. | Hotkey and click triggers. The wireframe. |
| 3 | Don't say "check out". Say something simple like "safe" (read as "save"). Make the instructions clearer in the expanded state, island or not. No AI slop patterns. | "Save" everywhere. Footer key hints name the real key. Banned words and symbols list (section 5). |
| 4 | When I capture something I want to add a note right then, not click "note", not go into the panel first. | Save first, then the note card opens with the field already focused. Return saves the note. |
| 5 | For agents (read as "agents"), the key interaction is copying an auto-generated comment based on the location or properties of the object. The hot corner (read from "hard corner") must depend on macOS settings, not be guessed or hard-coded. The interface should be as minimal as possible. No overwritten text (read as "too much text"). | Copy is the only agent interaction, built by template. Corners come from macOS. Word budgets per state. |
| 6 | Asked how the app can be signed, MIT or Apache, and whether it is free. Then: "Free is fine, and also MIT sounds good." | Free Personal Team signing, MIT license. No distribution to other people. |
| 7 | Wrote a handover so the next chat can start. | `HANDOVER.md`. |
| 8 | Design high fidelity prototypes before any build. Note UX patterns, decisions and feedback. | This file and the prototypes in `designs/`. |
| 9 (now) | Answered four design questions (section 9): settings on the macOS menu bar, plus a window on launch with a library of previous notes and agent-context Copy. Dark only. "Be as close to SwiftUI as possible." One active project, switched in the panel title. | Section 9. |

Not feedback: two "try again" messages were retries after the API returned 403 errors.

## 2. Decided (do not reopen)

- Name: Annote.
- One panel, two presentations: notch on notched Macs, floating pill elsewhere. Same content. Chosen per display, with a manual override.
- Three triggers, one destination: hotkey, click on the notch or island, hot corner. No fourth.
- Hotkey default `⌃⌥Space`, rebindable. Saves first, then the note card opens with the note field focused.
- Note card keys: `Return` save the note. `⌘Return` save and copy. `Esc` skip the note, keep the item. Hotkey again or clicking back into your app saves what is typed and closes.
- Click opens the panel: Inbox (only when it has items), Timeline, Summary. Note field at the top, focused.
- Copy is the only agent interaction. Templated text, no model, same item gives the same text. Item numbers (`#112`) lead.
- Hot corner is off by default, one corner, listed from macOS. Taken corners are disabled and name the macOS action. If macOS takes the corner later, ours turns off and says so in the island.
- Minimal copy. Plain words. Word budgets (section 5).
- Local-first. Plain files are the source of truth. Figma over REST only.
- Out of scope for v1: motion-frame video, iPhone companion, MCP server, case-study assembly, sending to an agent from the app.

## 3. Open items that touch the design

| Open item | How the prototype handles it |
|---|---|
| Does v1 have an Inbox, and what feeds it? Wireframe has one. `AGENTS.md` names Figma polling and Claude transcripts as sources and dropped dedupe. | Design the Inbox. Keep it self-contained so cutting it removes one tab and one count badge, nothing else. Mark it "open" in the prototype notes. |
| Keep or cut the inactivity reminder. In the wireframe and the word budgets, not in the rules. | Design it. Same treatment: self-contained and marked open. |
| Chat apps cannot open an image path. Should Copy also put the image on the clipboard? | Not decided. Do not design a second Copy button. Show the path line as the templates define it. |
| Quote injection. No warning line, by choice. | Do not add one. |
| Hotkey conflicts are not checked. | UX to propose where a conflict message would live. |

## 4. UX patterns in the product

These are the patterns the design has to keep. Each one traces to a decision or a rule.

1. **Save first, annotate second.** The item is written the instant the trigger fires. The note is optional. Skipping it keeps the item and labels it "No note". Nothing the user does afterward can lose the save.
2. **One destination.** Every trigger ends in the same item model and the same note card.
3. **The island never steals the keyboard.** It is non-activating. It takes the keyboard only when the user saves with the hotkey or clicks. A hot corner never takes it from someone who typed in the last ~2 seconds. That state says "Click the note to type."
4. **Keys are live only while the island has the keyboard.** Esc and ⌘Return work then. While the user's app has focus, only Annote's global hotkeys are ours. Undo and Copy are buttons, never shortcuts.
5. **Progressive disclosure in four steps.** Collapsed (4 words), hover (says what the hotkey will save right now), note card, panel. Nothing is explained that the control cannot explain itself.
6. **Absence as a signal.** The Inbox tab and the count badge exist only when there is something in the Inbox. No empty Inbox.
7. **Self-releasing card.** An empty note card hands the keyboard back after ~8 seconds. A card with text never closes by itself. Clicking away saves the text.
8. **Truth comes from the system.** Hot corner options are read from macOS, not hard-coded. A disabled option names the macOS action that holds it. If the system changes, the app corrects itself and says so.
9. **Deterministic Copy.** Built from where the item lives and what it is. Notes cut to 280 characters, quotes to 140, ending in "...". The full note stays in the app.
10. **Citations, not claims.** The Summary cites item numbers and never states a decision the user did not record. Items with no note appear as "No note: #111".
11. **Errors state the problem and the fix.** No apologies. 12 to 20 words.
12. **Dwell, cooldown and drag guard** on the hot corner: pointer rests ~0.4 s, ignored while a button is held, ~1.5 s cooldown.

## 5. Language and visual rules that are already set

Word budgets, UI words only, user text excluded:

| State | Words |
|---|---|
| Collapsed | 4 |
| Hover | 22 |
| Note card | 16 |
| Drag over | 4 |
| Reminder | 20 |
| Errors | 12 to 20 |
| Panel title, tabs and footer together | 24 or fewer |

Say "save", never "capture" or "check out". Tabs are Inbox, Timeline, Summary.

Banned: em dashes, middots as separators, decorative symbols (✓ ✕ ● ○ ＋ ▾), emoji, exclamation marks, "AI-powered", and filler such as seamless, effortless, powerful, simply, just. Use words and real buttons. Key hints use the key's own name in a key cap.

Consequence for the visual design: there are no icons to lean on. Hierarchy has to come from type, weight, spacing, tone and motion.

## 6. What a prototype cannot prove

Keep these visible in the prototype notes so nobody mistakes a good-looking screen for a working one.

- That a non-activating panel can take the keyboard on save and hand it back cleanly. This decides the whole save flow. The fallback is "click the card to type".
- Notch geometry on a real display. Any notch size in the prototype is approximate.
- That a global mouse monitor sees the hot corner without extra permission, including full-screen apps and every display.
- That Screen Recording and Accessibility grants survive rebuilds with a free certificate.

## 7. Gaps the wireframe does not cover

The wireframe's side controls were review tools, not product. These need a UX answer before they can be designed:

1. **Where settings live.** Hotkey rebind, hot corner picker, display override (notch or island), and a way to read the macOS corner list all need a home. `AGENTS.md` bans a settings link in the island.
2. **First run and permissions.** Screen Recording, Accessibility and Automation are requested at first use with a one-line reason. The wireframe shows only one permission error.
3. **Projects.** The wireframe shows one project name. Passive sources are opt-in per project. How a project is created, picked or switched is undefined.
4. **Figma token setup.** The error says "Add token". Where the token is entered is undefined.
5. **Empty, loading and partial states.** Empty Timeline, empty Summary, Summary for a past week, a Figma poll in progress, a screenshot in progress.
6. **Item actions.** Edit a note after saving, delete an item, open the saved image.
7. **Confirmations.** The wireframe shows a toast at the bottom of the screen. In the real app that is a second window. Decide whether confirmations live inside the island instead.
8. **Summary export.** Copy exists. Any other export is undefined.

## 8. What the high fidelity pass has to show

- The collapsed island on a notched display and on a display without one.
- Hover, note card (typing and "Click the note to type"), panel with all three tabs, drag over, reminder, and the four errors.
- Item kinds: Frame, Text, Build, Image, Note, in Timeline and Inbox.
- The Copy output for each kind, so the template is visible.
- The gap items in section 7, once UX has answered them.
- Motion for the transitions between the four disclosure steps, with a reduced-motion version.
- Fake data only. Never real transcripts or real Figma content.

## 9. Answers to the design questions (2026-12-08)

Asked by the Chief of Staff before any design work started. Quoted answers are the owner's words, typos included.

| Question | Answer | What it changes |
|---|---|---|
| Where do settings live? | "It can be on the macos menu bar with the options, and also on launching the app - they can see a library of previous notes. Also agent context copu-paste can be accessed here as well" (read as "copy-paste") | Adds a menu bar icon with a menu (settings and options). Adds a window that opens when the app launches: a library of previous notes, with agent-context Copy available there too. |
| Light mode? | First answer: dark only. Replaced later the same day: "It can be native based on macos theme, but the dynamic island/notch windows is always dark". | The notch, the island and everything that drops down from them are always dark. Native windows and menus (library window, Settings, first run, menu bar menu) follow the macOS theme, so they need a light and a dark version. A review toggle switches the native windows only, never the island. |
| How many visual directions? | "Be as close to swiftui as possible" | Not a count. Read as a style constraint: use native SwiftUI and macOS controls, materials, system type and standard layout, so the design maps straight to a build. One direction, close to native. Not confirmed as "one", so ask if unsure. |
| Projects? | One active project, switch in the panel title. | Hotkey always saves into the active project. Never guessed from the frontmost app. First project created at first run. |

Not asked, so the default stands: Summary export is Copy only, past weeks reached by stepping back a week.

### Conflicts these answers create with `AGENTS.md` (the owner has to settle these)

1. **A menu bar icon is a second surface.** `AGENTS.md` says "no settings link in the island". A menu bar item does not break that line, but it is new and not in the wireframe.
2. **A launch window with a library of notes is a fourth way to read the log.** The island already has Timeline and Summary. The answer asks for the library on launch. Open: is this a full window (SwiftUI `Window`), and does it replace Timeline in the panel or sit beside it?
3. **Copy for agent context in that window.** `AGENTS.md` defines Copy per item and for Summary. A library window adds more places for the same Copy button. It must use the same templates. No new copy format.
4. **Settled.** The owner chose: native windows follow the macOS theme, the notch and island are always dark. Open design risk: the island is dark over a light desktop and a light window can sit next to it. Check that they do not clash.

### Status of the four conflicts (2026-12-08)

| # | Conflict | Owner's answer |
|---|---|---|
| 1 | Menu bar icon is a second surface | Approved. Build it. |
| 2 | Launch window with a library of notes | "Let's see how it goes as planned". Design the Chief of Staff's plan, state it as an assumption, judge it in the prototype. |
| 3 | Copy in more places | "OK". Same templates, no new format. |
| 4 | Dark only versus native SwiftUI | Native windows follow the macOS theme. Notch and island always dark. |

General rule from the owner: "Add that in, don't just stick to the wireframe based on my feedback." The owner's feedback beats the wireframe in the prototypes. `AGENTS.md` is updated after the owner has judged them.

## 10. Reference: the current Margin app (2026-12-08)

The owner shared four screenshots of "the current Margin app UI". They are saved in `designs/references/`. The owner pointed at two things: "they have projects in the library app, and also the small banner where you can capture things".

Margin appears in the owner's first message of the earlier chat ("Margin adds toggleable inactivity nudges"), and the screenshots show it holding projects named Margin and Umbrella. How Margin relates to Annote (same product renamed, a rebuild, or a separate lighter app) was not said. See open question below.

### What each screenshot shows

| File | What is visible |
|---|---|
| `margin-1-timeline.png` | Library window, light theme. Inset rounded sidebar: "All projects", a "Projects" label, project rows with a square thumbnail (Margin selected, Umbrella), "New project", then "Hand off" and a user row (avatar, name, up-down chevron) at the bottom. Top centre: a "Close-up / Big picture" switch with a black marker. Search icon top right. Main area: a vertical timeline. Each entry has a date ("Nov 5"), a dot on the line, a title ("Getting the demo ready"), a count in monospace ("2 artifacts") and thumbnails of the artifacts. A floating switch at the bottom centre: "Timeline" (selected, black pill with icon) and "Themes". |
| `margin-2-all-projects.png` | "All projects": a grid of project cards, each a large thumbnail, the project name, and a count at the right ("27 artifacts", "146 artifacts"). A floating plus button at the bottom right. |
| `margin-3-themes.png` | The same window with "Big picture" and "Themes" selected: a free canvas on a dotted grid, with clusters of tiny artifact thumbnails. Each cluster has a title and a monospace count ("28 artifacts"). |
| `margin-4-capture-banner.png` | A small pill. A switch with "Screenshot" (selected, black pill with icon) and "Record", then the hint "Drag an area or click a window". |

### What this changes in the prototypes

Taken from the references, because the owner pointed at them and said not to stick to the wireframe:

1. **Library window structure.** Sidebar with projects (thumbnail and name), "All projects" as a grid of cards with name and count, "New project", the user row at the bottom. Project switching happens here as well as in the panel title.
2. **Timeline in the library.** Date, dot on a line, title, count, thumbnails. This answers the open question of what the library shows and how it differs from the panel's Timeline: the panel is the quick, text-first log, and the library is the visual one with thumbnails.
3. **Floating segmented switch** at the bottom of the window for changing views.
4. **Capture banner.** A small bar with a mode switch and a one-line hint. It informs the screenshot state, which is the hotkey's fallback when the frontmost app has nothing better to save.

Seen but NOT adopted until the owner says so, because `AGENTS.md` puts them out of v1 or they break a rule:

| In the reference | Why it is held back |
|---|---|
| "Record" (video) | Motion-frame and video capture are out of scope for v1. |
| "Hand off" | Sending to an agent from the app and a brief folder are out of scope for v1. Copy is the only agent interaction. |
| "Themes" and "Big picture" (clusters on a canvas) | Grouping artifacts into themes is synthesis the app does not do in v1 (no model calls). The Summary is the synthesis. Case-study assembly is out of scope. |
| Icons beside labels | `AGENTS.md` bans decorative symbols. Native sidebars normally carry icons. Open: allow standard SF Symbols in the native windows only, and keep the island icon-free. |

### Open questions for the owner

1. **Is Annote the new name for Margin, a rebuild of it, or a separate app?** It changes whether the library should match Margin closely or just borrow from it, and whether the earlier name check still matters.
2. **Are Record, Hand off and Themes wanted in v1?** They are held back as above. Say so and they come in.
3. **The reference capture banner is light.** The island is always dark by the owner's rule. Assumption: in Annote the capture state is part of the island, so it is dark. Say if the banner should stay light.

## 11. Reference: the Margin note card for a screenshot (2026-12-08)

The owner shared two more screenshots with the note: "This is for saving a screenshot". Saved as `designs/references/margin-5-note-card-empty.png` and `margin-6-note-card-typing-project-menu.png`. This is the surface our wireframe calls the note card, so it carries more weight than the library references in section 10. The thumbnail inside the cards is a screenshot of Margin's own library, so it is the owner's real work. Use invented content in the prototypes.

### What is visible

| State | What the screenshot shows |
|---|---|
| Empty (5) | A light card, rounded on all corners. Header left: "Saved to **Margin** with a down chevron". Header right: a key cap "esc" and "to dismiss". Centre: a thumbnail of the screenshot. Bottom: a microphone button, then the field with a blue caret and the placeholder "Why this?". |
| Typing, project menu open (6) | The header hint changes to a key cap "return" and "to save". The project name opens a native menu listing the projects (Margin, Umbrella), with a blurred material. The field holds the typed note. The mic is still there. |

### Patterns worth keeping

1. **Say where it went.** "Saved to Margin" confirms the save and the project in four words, and the project is a control.
2. **Re-file at the moment of save.** The project menu lets the owner move a just-saved item. This extends the earlier answer (one active project, switch in the panel title). It does not break "never guess from the frontmost app".
3. **One key hint at a time.** Empty shows only the key that applies (esc), typing shows only return. This is leaner than the wireframe, which lists three keys at once. It still has to find room for `⌘Return` (save and copy), Copy and Undo, which are decided and not in the reference.
4. **Preview of what was saved.** A thumbnail confirms the right thing was captured.
5. **"Why this?"** The placeholder asks for the reason, which is the product thesis (the unit is a decision, Annote records why). It is two words, against "Add a note" in the wireframe. Recommended to adopt.
6. **Native menu.** The project picker is a standard macOS menu, not a custom dropdown. This matches "as close to SwiftUI as possible".

### Differences from decisions already made (the owner has to settle these)

| # | Reference | Decided so far | Prototype treatment |
|---|---|---|---|
| 1 | The card is light. | The notch and island, and everything from them, are always dark (owner, 2026-12-08). The owner said that before sharing this, so it is not clear whether the card is meant to be an exception. | Keep it dark. Include a review-only light variant of the note card, labelled as not the decided direction, so the owner can compare. |
| 2 | A microphone button sits beside the note field. | Voice input is not in `AGENTS.md`, and it is not on the out-of-scope list either. | Design it as open. Needs Microphone and Speech Recognition permission. Local-first says no network calls, so recognition would have to run on the device. That is unverified for the owner's macOS version and language. Likely reason it is there: the owner dictates (earlier messages read as dictated). |
| 3 | Icons: a mic and a chevron. | Banned: decorative symbols. Section 10 proposed icons in native windows only and an icon-free island. | A mic and a chevron are functional, not decorative. Allow them in the card if `ux` and `ui` agree each earns its place. Otherwise use a word. State it as a departure. |
| 4 | "esc to dismiss". | Esc skips the note and keeps the item. With text typed, Esc drops the text (`AGENTS.md`). | "Saved to Margin" already says the item is kept, so "dismiss" closes the card only. The typing state does not mention Esc, which hides that Esc drops text. `ux` to decide whether that is acceptable. |
| 5 | No Copy or Undo. | Copy and Undo are buttons on the note card. | Keep them. Margin has no agent Copy. `ux` finds the quietest place. |

### New questions for `ux`

- Choosing another project in the menu: does it move this item only, or also change the active project? Assumption: this item only.
- A screenshot has an area-selection step first (the capture banner in section 10). When does the item count as saved: at the hotkey, or when the area is chosen? Assumption: when the area is chosen, and Esc during selection saves nothing. This is a change to "the item is saved the instant it's triggered".
- What does the card show for Text, Build and Note, which have no image? Assumption: Text shows the quote, Build shows the changed files, Note shows no preview and is compact.
- How big can the card be before it covers the user's work? Scale in the reference is unknown, so no size is taken from it. Whether the card grows out of the notch in notch mode, or floats in island mode, is unchanged.

### Word budget check on the reference copy

The note card budget is 16 UI words, counted with `/[A-Za-z0-9#'’]+/g`. "Saved to Margin" is 3, "esc to dismiss" is 3, "Why this?" is 2, "return to save" is 3. With Copy and Undo added, that is well inside the budget.

## 12. Answers on Margin, scope and the note card (2026-12-08)

| Question | Owner's answer | What it changes |
|---|---|---|
| Is this Margin renamed? | "It's Annote - a separate app. I'm thinking to make it Annote to make it shorter" | The app is separate from Margin. The prototypes use the name **Annote**. Read as a decision, because the owner's folder is already `annote`. `AGENTS.md`, `HANDOVER.md`, the wireframe and the vault path use Annote now. Annote has not been checked for clashes with an existing app or trademark. |
| Record, Hand off, Themes in v1? | "I want record, and handoff, and themes." | All three come into scope. They were out of v1 in `AGENTS.md`. See below. |
| Reference card is white | "The reference is white but thet's just for your reference, you can use the native theme that's okay" | White is not a requirement. Read as: no need to copy the white card. Whether the note card follows the macOS theme or stays dark like the island is not stated. Assumption: it stays dark, because it grows out of the island. The review-only light variant stays, as a comparison. |
| Voice dictation? | "Yes, that will be nice." | Design it. Still unverified: on-device recognition on the owner's macOS version, and Microphone and Speech Recognition permission. |

### What the three new features need, none of which is decided

These are not designed by the owner yet. `ux` proposes, labels each as an assumption, and the owner judges the prototype.

1. **Record.** Screen video capture. Needs Screen Recording permission (already needed for screenshots), a start and stop control, a maximum length, a thumbnail, and a storage rule. It adds an item kind, `Video`, to the data format. `AGENTS.md` says a format change needs a version field and a migration. Copy needs a template for it: path, length, app, note. The hotkey's fallback and the capture banner are where Screenshot and Record sit together.
2. **Hand off.** Not defined anywhere. In Margin it is a sidebar entry with a theme called "Hand-off: from archive to case study" next to it, so it probably means passing the project on, but that is a guess. `AGENTS.md` still says "sending to an agent from the app" is out and "Copy is the only agent interaction". The owner earlier asked for agent context copy-paste in the library window. Assumption for `ux`: Hand off bundles a project (or a week) into the same Copy comments in one go, for pasting, with nothing sent anywhere. Flag it if that is wrong.
3. **Themes.** Grouping items into named clusters, with a "Close-up" (timeline) and "Big picture" (themes) switch. `AGENTS.md` says no model calls in v1, and the Summary is the only synthesis. Assumption for `ux`: the owner makes the themes by hand (name a theme, add items to it), and the app never groups items on its own. Flag it if the owner expects automatic grouping, because that needs a model.

### Rules these three must still keep

- Local-first, no network calls except the Figma REST API.
- Copy uses the same templates. Hand off must not invent a new format.
- The Summary cites item numbers and never invents a decision.
- The island stays minimal and inside the word budgets. These three belong mainly in the library window, which has no word budget yet. `ux` proposes one.

## 13. Proposal, not decided: Figma frame to a coding agent (2026-12-08)

Owner's words: the use case is "to leverage a figma frame and Figma MCP to provide context for a coding agent", with the "most simple flow", "can be complicated on our side but has always be simple for the user". The owner also said Video moves to a later phase, and that more PRD changes are coming. Not sent to the design agent yet.

### What the Figma MCP tool schemas say (read from the tool definitions, nothing was called)

- A frame is read by file key plus node ID. Both come from a Figma link that has `node-id` in it. A link without it gets a request for a node-specific link.
- The desktop server can also report the currently selected nodes. That changes whenever the designer clicks, so it is not a stable thing to hand to an agent.

### Recommended flow (user side: select, press, type why, paste)

1. In Figma, select a frame. Press the Annote hotkey.
2. Annote gets the frame's link, saves a Frame item, and opens the note card ("Why this?").
3. Return saves. Command Return saves and copies.
4. Paste into the coding agent. The comment already carries the Figma link and the why. An agent with the Figma MCP set up reads the frame from that link.

Why a link and not "use my selection": the link pins the exact frame and the reason it was chosen. The selection is gone as soon as the designer moves on. This is also what Annote adds that the MCP alone does not: the why, and a stable pointer.

### What is complicated on our side

| Piece | Approach | Status |
|---|---|---|
| Getting the link without the user copying it | On the hotkey, Annote sends Figma's "copy link to selection" keystroke (Command L, from memory), reads the clipboard once, then restores what was there | Unverified. Needs Accessibility permission. Overwriting the clipboard briefly has to be undone cleanly. |
| Fallback if that fails | Use a Figma link already on the clipboard (the wireframe's behaviour). Otherwise the existing error: "Nothing to save. Copy a Figma frame link first." | Decided in the wireframe |
| Link must have `node-id` | Parse it. A file link with no frame gets an error that says to select a frame | Parsing is already on the test list |
| Name, size, file, page, image | Figma REST with a token, as `AGENTS.md` says | Field names unconfirmed |
| Agent has the Figma MCP | Annote cannot check this. The comment works as plain text without it, and carries the image path as the fallback | Known limit |

### Not recommended

- Annote acting as an MCP client to read Figma's live selection. It needs a local connection that `AGENTS.md` does not allow, the selection is unstable, and the server is unverified.
- A second Copy button for agents. Copy stays one button.

### Decisions the owner has to make

1. **Is this what "Hand off" means?** If so, Hand off is the frame-plus-why paste for a coding agent, and my earlier guess (bundle a week into one paste) is wrong. Both can exist.
2. **Does the Frame comment get one fixed instruction line**, such as "Read this frame with the Figma MCP"? `AGENTS.md` says agents need context, not a workflow, and the comment is kept short on purpose. Without the line, an agent that has the MCP will probably still recognise the link, which is unverified.
3. **Send the keystroke to Figma for the user?** Fewer steps, but it needs Accessibility permission and touches the clipboard. The alternative is the user copies the link first, which is one extra step every time.
