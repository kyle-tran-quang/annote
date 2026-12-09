# Annote: native component addendum (02b)

Written 2026-12-08 by the design-systems agent, for the `ui` agent. Design only. No Swift exists. Read with `02-native-component-map.md`. Where the two disagree, this file wins.

Labels, as in 02:
- **[known]** general platform knowledge I am confident about.
- **[unverified]** from memory, or depends on the OS version or a real device. Check on a real Mac.
- **CUSTOM** no standard native equivalent. `ui` has to define it.
- **[coordinator answer, assumed]** an answer from the coordinator, not from the owner.

I had no Mac and made no network calls. I give no hex, alpha or pixel values, because I am not sure of them. Where a number would be a guess, there is none.

---

## 0. What this file replaces in 02

| 02 section | Status |
|---|---|
| 1, table row "Dark only, including every window" | Replaced by section 2 here. |
| 2, items 1 and 3 (which macOS look, windows follow system appearance) | Replaced by answer Q1 (section 5) and section 2. |
| 3, "Fill" row (notch and island) | Answered by Q3. |
| 6, last bullets (does the menu follow forced dark, what the menu bar item shows) | Replaced by 2.3 and Q5. |
| 7, "Tabs: recommend one scrolling grouped Form" | Replaced by Q6 (`ux` decides). |
| 8, launch-at-login bullet and "open question stands" bullet | Replaced by Q7 and 3.1. The rest of 8 stands and is extended by 3.1. |
| 9, first-run window | Answered by Q9. |
| **10, "Dark only, forced"** | **Replaced entirely by section 2.** The advice to set `NSApp.appearance` to dark is withdrawn. |
| 11, symbols table | Extended by section 4. The icon ban now splits into island and native windows. |
| 12, token categories | Replaced by section 6. The typeface part of 12 stands. |
| 13, items 7, 8 and 11 | Amended: 7, cards are allowed in the Library's All projects grid and the Big picture clusters only (CUSTOM, from the references). 8, it describes the dark set and the island; the light set is in 2.4. 11, the icon fallback applies to the island only. |
| 14, open questions | Replaced by section 5. |

Everything else in 02 stands: the island container and states, the note card, the panel, the menu bar mechanics, Settings, typeface, and the web-prototype tips in 13.

---

## 1. Sources checked, and the audit again

**Read:** `designs/02-native-component-map.md`, `designs/00-decisions-and-patterns.md` (all, with sections 9 to 13 closely), `designs/01-ux-direction.md`, `AGENTS.md` (from the project instructions, not edited), `.claude/agents/ui.md`, and all six images in `designs/references/` by viewing them.

**Searched again (2026-12-08):**
- Glob `**/*` in the project: 18 files. `.claude/agents/` four files. `wireframes/` two (`index.html`, `app.js`). `LICENSE`, `AGENTS.md`, `HANDOVER.md`. `designs/`: `00`, `01`, `02`, and six PNGs in `references/`. (02 said 11 files and listed 10. No effect on the verdict.)
- Glob for `*.json, *.css, *.scss, *.fig, *.sketch, *.swift, *.yml, *.yaml, *.mdx, *.html, *.svg`: only `wireframes/index.html`. **No HTML exists in `designs/` yet.**
- Grep for `figma.com/design`, CSS custom property declarations, "design token", "design system", "Storybook", "tokens.json": the same hits as before. `wireframes/index.html:8` has one `:root` with five variables. `wireframes/app.js:8` and `designs/01-ux-direction.md:453` hold a fake Figma link (`EXAMPLE`). The agent files mention the words only.
- I did not query Figma. There is no real Figma link.

**Verdict: still no design system.** The new files are not one:
- `01-ux-direction.md` gives flow, states, copy and word budgets. Content rules, not visual rules.
- `references/*.png` are six screenshots of the owner's separate app (Margin). Structure and feel only. They hold no tokens, code or sizes to use.
- `02` is a platform map.

`ui` defines the tokens in the first prototype file, as `ui.md` says.

**About the references.** They show the owner's real work. Never reuse their thumbnails, text, project names or the user name in the prototypes. Use invented content. Do not copy their pixel sizes. I could not tell from a still image what the thin black vertical bar beside the top switch is (a slider thumb, a drag handle, or a capture artefact). See issue 2.

---

## 2. Section 10, replaced: an always-dark island and themed windows

### 2.1 The rule

| Scope | What is in it | Appearance |
|---|---|---|
| **Island** | Notch, island, collapsed, hover, note card, panel, selection, capture banner, recording, drag over, reminder, errors, and everything that grows out of them | Always dark, in both macOS themes, over a light and a dark desktop. Fixed tokens. |
| **Native** | The menu bar item's menu, the Library window, the Settings window, the first-run window, and the popovers, sheets and context menus those windows open | Follows the macOS theme. A light set and a dark set of tokens. |
| **System** | Permission prompts, pickers, alerts, the menu bar strip, the screen-capture indicator | Drawn by macOS. Not ours. The prototype shows labelled placeholders. |

### 2.2 How a SwiftUI and AppKit app does it

1. **Do not set `NSApp.appearance`.** Leave it nil so every window follows the system **[known]**. Setting it would force every window and every app-owned dialog.
2. **Island: set the panel's own appearance** to `NSAppearance(named: .darkAqua)` **[known]**. An `NSWindow` takes an appearance and its views resolve semantic colours in it. This reaches AppKit-backed controls in that panel (text field, caret, selection, buttons, segmented control) and no other window.
3. **Island root view: `.preferredColorScheme(.dark)`** **[known API]**. Whether it has any effect on a view hosted in a custom panel, outside a SwiftUI scene, is **[unverified]**. Set both and test. The panel appearance is the one to rely on. `.environment(\.colorScheme, .dark)` changes SwiftUI-drawn colours in a subtree but may not recolour AppKit-backed controls **[unverified]**.
4. **Library, Settings, first run: set nothing.** No appearance, no preferred colour scheme. They follow the system and redraw live when the user switches theme, or when Auto switches by time of day **[known]**.
5. **Native colours:** system semantic colours and hierarchical styles. Custom colours (timeline line and dot, canvas dots, card edge) are colour sets in the asset catalog with a light and a dark variant **[known]**. Q2 says "fix any custom colour". Read it as one hue family, still with two variants so contrast holds in both.
6. **Island colours are fixed values, not semantic.** The notch fill must be the same black as the hardware notch, so no semantic colour there **[known reasoning, 02 section 3]**.
7. **Materials:** native windows use system materials, which follow theme and wallpaper **[known]**. Reduce Transparency makes them opaque, and Increase Contrast strengthens edges **[known settings; exact results unverified]**. The island is solid, so neither touches it.

### 2.3 What macOS draws, and in which theme

| Thing | Drawn by | Theme it uses | Prototype |
|---|---|---|---|
| Menu bar menu (`MenuBarExtra` `.menu` style) | System menu, cannot be restyled **[known]** | The system's, since we override nothing **[expected; unverified]** | A lookalike in the native set, labelled "system menu, approximation" |
| Menu bar strip and the item's mark | System **[known]** | Tinted by the system. It adapts to the wallpaper as well as the theme **[known that it adapts; exact rule unverified]** | Tie the strip's tint to the **desktop** toggle, not the native theme toggle |
| Permission prompts (Screen Recording, Accessibility, Automation, Microphone, Speech Recognition) | System. They carry the app's name and icon and the usage strings we supply **[known]** | The system's **[expected; unverified]** | A labelled placeholder in the native set. Name the permission. Show our usage string as text. Draw no fake prompt. |
| Folder picker ("Choose folder"), alerts, the screen-capture picker (`SCContentSharingPicker`, macOS 14 and later **[known it exists]**) | System | The system's | Labelled placeholder |
| Screen-recording indicator, and the orange microphone indicator while dictating | System **[known that macOS shows them; look and place unverified]** | System | Labelled placeholder in the menu bar strip. Never imitate or hide them. |
| A menu opened from inside the island (the project menu, a right-click on a panel row) | System menu | **[unverified]** It may inherit the panel's dark appearance, or use the system's. | Default dark. Add one review state showing the light version. See 3.6. |

A light system prompt can appear over the dark island. That follows from the owner's rule and is not a bug. 00 section 9 already lists a clash between a light window and the dark island as a design risk.

### 2.4 How the system's semantic colours differ between light and dark

Principles I am confident about. **No values are given.** Sample a real Mac in each theme to get them, and do not claim `ui`'s tokens equal the system's.

| Role | Light | Dark | Look up |
|---|---|---|---|
| Text, primary | Near-black | Near-white | `labelColor`, `.primary` |
| Text, secondary, tertiary, quaternary | Lower-contrast steps, made by transparency of the same base | Same idea from white | `secondaryLabelColor`, `tertiaryLabelColor`, `quaternaryLabelColor`, `.secondary`, `.tertiary`, `.quaternary` |
| Placeholder, disabled | Fainter than secondary | Same | `placeholderTextColor`, `disabledControlTextColor` |
| Separator | Thin, translucent, dark-based | Thin, translucent, light-based, and less conspicuous | `separatorColor` |
| Window background | Light grey, not white | Dark grey, not black | `windowBackgroundColor` |
| Content areas (lists, text fields, detail pane) | **Lighter** than the window chrome | **Darker** than the window chrome | `textBackgroundColor`, `controlBackgroundColor` |
| Sidebar | Translucent, tinted by the wallpaper | Same, in dark | `.sidebar` material |
| Bordered button | Light fill with a faint edge | Translucent fill lighter than its surface | system |
| Default button | Accent fill, white text | Accent fill, white text | `.borderedProminent` |
| List or table selection, key window | Accent fill, white text | Same | `selectedContentBackgroundColor` |
| Selection, inactive window | Grey | Grey | `unemphasizedSelectedContentBackgroundColor` |
| Sidebar selection | A rounded highlight. Fill, text colour and icon colour differ by OS version and accent setting **[unverified]** | Same | system |
| Accent | The user's pick. Default is blue. | Same pick, tuned for dark | `controlAccentColor`, `.tint` |
| Focus ring | Accent-tinted | Accent-tinted | system |
| Error | System red | A slightly different red | `systemRedColor` |
| Window edge and shadow | Soft shadow, little edge | The shadow is hard to see. A thin light edge helps. | system |

Two points that decide a CSS set:
- **Do not invert.** The relation between layers flips. In light, content areas are lighter than the chrome around them. In dark they are darker.
- The accent follows the user's System Settings. Graphite makes controls grey **[known]**. Custom colours do not follow it.

### 2.5 How `ui` models it in CSS

Names below are illustrative. `ui` chooses them.

1. **Three scopes**: native windows, the island, and the desktop backdrop with its menu bar strip.
2. **Native tokens are declared twice**, once under a light selector and once under a dark selector (for example `[data-theme="light"]` and `[data-theme="dark"]`), on a native-window scope. **Island tokens are declared once**, on the island scope, with no theme selector.
3. **Custom properties inherit.** An island element inside a themed ancestor would pick up native values. Prevent that three ways. Use separate prefixes for the two sets. Never let the island read a native token. Put the theme attribute on each native window (or on a layer holding only native windows), never on `body` or the desktop.
4. **Shared components** (item row, Copy button, key cap, text field, segmented switch) read role-named aliases. Each scope maps the aliases to its own set. Write each component once.
5. **Structural tokens** (type sizes, spacing, motion) are shared and not themed. Radii and materials are swappable per macOS look (Q1).
6. **`color-scheme`** is set per scope: `light` or `dark` on each native window, matching its theme, and `dark` on the island **[known CSS]**. Browser-drawn parts (inputs, caret, scrollbars) then match. Use `prefers-color-scheme` only to pick the toggle's starting position. The toggle is the source of truth.
7. **Two independent review controls.** (a) Native theme, light or dark: sets the theme attribute on native windows only. (b) Desktop, light or dark wallpaper: swaps the backdrop and the menu bar strip tint. Recommended because a real Mac can pair either theme with either wallpaper. A third, off by default, belongs to the note card's review-only light variant. It has its own label ("review only, not the decided direction") and its own tokens, and it must not leak into the island set.
8. **A check `ui` can run.** After flipping (a), every computed colour inside the island is unchanged. After flipping (b), only the backdrop and strip change.
9. **Contrast.** Translucent native surfaces (sidebar, popovers, menus) get checked in two themes over two wallpapers, four combinations, to WCAG AA. The solid island needs one check per wallpaper for its edge and shadow in island mode.
10. **Theme flip:** no long transition. macOS redraws at once or with a quick fade **[unverified]**.
11. **Thumbnails are content.** Do not theme them. Give cards and thumbnails an edge token so a light image does not dissolve into a light window, or a dark one into a dark window.
12. **Lookalike system pieces** (menus, popovers, alerts, prompts) are labelled as approximations.

---

## 3. Native notes for each new surface

### 3.1 Library window

| Part | Native choice | Label |
|---|---|---|
| Window | `Window` scene, single instance, traffic lights, resizable, follows the system theme | known |
| Layout | `NavigationSplitView`. The sidebar column gets the system sidebar material. | known |
| Look | Under the macOS 14 look (Q1) the sidebar runs the full window height, flush to the window edge. The references show an **inset, rounded** sidebar and floating controls. That looks like a newer system look or a custom one, and I cannot tell which from a still image. **Make the sidebar inset, window radius and control shape tokens.** The inset is zero under the 14 look. | unverified |
| Sidebar list | `List(selection:)` with `.listStyle(.sidebar)`. "All projects" row, then a `Section` for projects. Selection means a destination. | known |
| Project row with a thumbnail | A composition: `HStack` of a clipped, rounded `Image` and a `Text`. A standard `Label` icon is a small symbol, not a picture. Custom row content in a standard sidebar list is allowed. Row height and thumbnail size versus the system "Sidebar icon size" setting: unverified. | known, with the noted gap |
| Where a project's thumbnail comes from | Not defined. Assumption: the newest item that has an image, else a plain placeholder tone. See open question 4. | assumed |
| Bottom actions: New project, Hand off, Settings | These are actions, not destinations, so they are buttons in `.safeAreaInset(edge: .bottom)` on the sidebar, with a divider. They are not selectable rows. Apple's Notes and Reminders put the add action at the bottom of the sidebar **[unverified, from memory]**. | known for the API, unverified for the convention |
| The reference's **user row** | **Not used.** Annote has no accounts. Its up-down chevron means "pop-up menu", which a Settings entry is not. | |
| Settings entry at the bottom | `SettingsLink` (macOS 14) as a plain row-like button in that bottom bar. By convention an item that opens a window ends in an ellipsis, but 01 4.1 left it off. Alternatives: a toolbar button, or the menu bar menu and ⌘, only. 01 wants a second way in because the menu bar item can hide behind the notch. | known |
| All projects grid | `ScrollView` with `LazyVGrid` and adaptive `GridItem`s. | known |
| Project card | A `Button` in plain style holding an image, a name and a count. **CUSTOM**: macOS has no standard card. Count with `.monospacedDigit()`. | known / CUSTOM |
| Card keyboard and VoiceOver | Each card is one element (name, count). Tab reaches each with Full Keyboard Access. **Arrow-key movement between cards in a lazy grid is not built in** **[unverified]**: CUSTOM gap. | |
| Floating plus button (bottom right in the reference) | No macOS convention for a floating action button **[known]**. Use "New project" in the sidebar bottom bar or the toolbar. | |
| Timeline | `ScrollView` with `LazyVStack`, not `List`, because `List` adds row separators and selection the timeline does not want. Per entry: a date column aligned to the line, a dot, a title, a count, a row of thumbnails (horizontal `ScrollView`, or the `Layout` protocol to wrap). | known |
| Dot and line | **CUSTOM.** `Circle` plus a line in each row's overlay, drawn full height so the segments join. A drawn shape, not a symbol character. Hide both from VoiceOver (`accessibilityHidden`). | known / CUSTOM |
| Timeline entry for VoiceOver | One container per entry: date, title, count, then each thumbnail labelled with item number, kind and title. | known |
| **What is an entry?** | The reference shows a titled group with a count. Annote has no such title in its data, and 01 groups by week then day. See issue 10. | open |
| **Floating switch** (Close-up / Big picture, or Timeline / Themes) | **CUSTOM overlay**: `.overlay(alignment: .bottom)` or `.safeAreaInset(edge: .bottom)`. The standard segmented `Picker` draws as a recessed rectangular track and cannot be restyled into the reference's black pill **[unverified for macOS 14]**. A custom look needs `accessibilityRepresentation` so VoiceOver still reads one segmented control **[known API]**, plus custom arrow-key handling. | CUSTOM |
| Native home for a view switch | The toolbar centre: `ToolbarItem(placement: .principal)` holding a segmented `Picker` (Finder's view switcher is there). Reuse-first says use this. The floating pill is a departure the owner can keep or drop. | known |
| Search | `.searchable(text:)`. On macOS 14 the field sits at the toolbar's trailing edge. ⌘F focusing it is **[unverified]**. `.searchScopes` exists **[known]**, but a second control is not needed if the sidebar selection is the scope (the reference does this). See issue 4. | known |
| Toolbar | `.toolbar`, `.windowToolbarStyle(.unified)`. The sidebar toggle is added by the system. Window title: `.navigationTitle`. | known |
| Item detail (01's detail: note, properties, image, comment preview, Edit note, Open image, Delete, Copy) | `.inspector(isPresented:)`, a trailing pane (macOS 14) **[known it exists; look unverified]**, keeps the timeline wide. The standard alternative is a third `NavigationSplitView` column. | known |
| Empty and no-match states | `ContentUnavailableView` (macOS 14), as in 02 section 8. Text-only form unverified. | known |
| If the app has no Dock icon | Accessory apps have no visible main menu. Commonly reported: standard key equivalents (copy and paste in fields, ⌘W, ⌘F, ⌘,) may not work unless a main menu holding them exists **[commonly reported; unverified here]**. 01 assumes no Dock icon. Check at the first spike. | unverified |

### 3.2 Big picture and Themes

The reference is a free canvas on a dotted grid. Each cluster has a centred title, a count in monospace and a scatter of tiny thumbnails.

| Option | What it is | Fit | Cost |
|---|---|---|---|
| Plain grid | `ScrollView` with `LazyVGrid` of cluster blocks | Easiest for keyboard and VoiceOver. All standard. | Loses the scattered, spatial look |
| Scrolling canvas with zoom | `ScrollView([.horizontal, .vertical])` with `MagnifyGesture` (macOS 14), or an `NSScrollView` with `allowsMagnification` in a representable **[known APIs]** | Closest to the reference. Pinch and two-finger scroll are native. | CUSTOM layout. Text scales with the zoom. |
| `Canvas` | Immediate-mode drawing, macOS 12 and later **[known]** | Fast with many thumbnails | Drawn items are not separate focus or accessibility elements. Hit-testing is by hand. `accessibilityChildren` can supply a tree **[known it exists; behaviour with `Canvas` unverified]**. |

**Recommendation (mine, not a rule):** draw the dotted grid in a `Canvas` as background only, and make clusters real views on top, so they are focusable and accessible. Clusters sit where the app lays them out. Dragging clusters would mean saving positions, which is a data-format change (`AGENTS.md`: a format change needs a version field). Assume not draggable in v1 and ask (open question 3).

**Custom gaps:** the dotted background, the cluster layout, the cluster block, the zoom steps between Close-up and Big picture, keyboard movement.

**Keyboard and VoiceOver.** Nothing on a canvas comes free. All CUSTOM:
- One accessibility container per cluster, labelled "{theme}, {n} items", with labelled items inside (`accessibilityElement(children: .contain)`, `accessibilityLabel`) **[known APIs]**.
- A rotor to jump between themes (`accessibilityRotor`) **[known API]**.
- Tab between clusters, arrows within one, Return opens the detail, Esc closes it. `.focusable()` and `.onKeyPress` exist on macOS 14 **[known]**.
- Zoom without a trackpad needs commands or on-screen steps. Menu commands hit the no-Dock-icon issue above.
- Reduced motion: no animated zoom. Instant or cross-fade.
- A list of the same data (a `List` with a `Section` per theme, reusing the Timeline entry) gives full keyboard and VoiceOver support. I suggest it as the accessible route.
- Never show theme membership by colour alone.

### 3.3 Theme actions: picker, Add to theme, rename, delete

Themes are made by hand (00 section 12). No suggestion or grouping feature.

| Action | Native choice | Notes |
|---|---|---|
| Add to theme (context menu) | `.contextMenu` on an item, with a nested `Menu` "Add to theme" listing themes and "New theme" **[known]**. Menu items are one line of text. A check mark on the current theme needs a `Picker` inside the menu **[unverified]**. | Also put it as a `Menu` button in the detail, for people not using right-click. |
| Drag a thumbnail onto a cluster | `.draggable` and `.dropDestination` **[known]** | A second route. Drop feedback is CUSTOM. |
| New theme | A popover with a name field, Create and Cancel. This is 01 2.5's project-creation pattern. | Reuse. Name taken: "That name is taken." as in 01. |
| Rename | `RenameButton` with `.renameAction`, or double-click the title, then an inline `TextField` **[known, macOS 13]**. Return commits, Esc cancels. | An empty name keeps the old one (assumed). |
| Delete theme | Removes the grouping only. Items stay. It is reversible, so no dialog is needed. Reuse 01 2.6's in-place "Deleted" with Undo. | Say that items are kept, in the same line. |
| If the owner wants a confirmation | `confirmationDialog` or `alert`. On macOS it is system-drawn and modal to the Library window, in the native theme **[known; sheet or alert form unverified]**. The "no modal" rule in `AGENTS.md` is about the island and does not cover the Library, but Undo is quieter. | |
| Remove one item from a theme | Context menu entry, same Undo pattern | |

Themes are managed in the Library only (assumed). Nothing for themes goes in the note card, whose budget is 16 words.

### 3.4 Hand off

What it is: bundles a project or a week into the existing per-item Copy comments, one paste, nothing sent. 00 section 13 proposes a different reading (frame plus why for a coding agent). That is not decided. These notes hold for the bundle reading.

| Option | Native | Fit |
|---|---|---|
| **Popover** (recommended, assumed) | `.popover(isPresented:arrowEdge:)` on a button. Transient: it closes on an outside click, and Esc closes it **[known]**. Opens beside a sidebar button with `arrowEdge: .trailing`. | Best for a small choice, a live count and one button |
| Sheet | `.sheet`. Slides from the title bar and blocks the window **[known]**. | Heavier than needed. Use only if the user must pick individual items, which is a new feature. |
| Split button | `Menu(content:label:primaryAction:)` (macOS 13) **[known]**. How it draws is unverified. | Weak. The count can only live in a menu item's one line. No room for a week stepper. A menu item subtitle may exist (I recall one added around macOS 14.4) **[unverified]**. |

**Popover contents**, from existing parts:
- A scope choice (this project, or a week). A segmented `Picker`, or two radio rows.
- For a week, the Summary's week stepper with the words Earlier and Later (Q4).
- The count as plain text ("{n} items") that updates when the scope changes. This is the "count before copying".
- A Copy button, disabled at zero, reading "Copied" for 2 seconds afterward (01 3.9).
- Do **not** use `ShareLink` or a share sheet. They imply sending, which is out of scope.

**Size risk.** `AGENTS.md` says tested worst cases stay under 560 characters per comment. Worst-case arithmetic: 100 items is up to 56,000 characters in one paste. Some chat apps may truncate or refuse that **[unverified]**. No cap is defined (issue 8). The order and separator between comments are not defined either. `ux` decides.

### 3.5 Capture banner, recording state and timer

**Capture banner**
- No standard bar exists. **CUSTOM** container, a small dark bar that is part of the island (00 section 10 assumption). Inside it, reuse a two-segment `Picker(.segmented)` with `.controlSize(.small)`, and a `Text` hint line. No new component. Words only in the island ("Screenshot", "Record").
- The switch works by pointer. Keyboard operation needs the panel to be key **[unverified]**. A click on it without activating the app **[unverified]**.
- Area selection: CUSTOM overlay windows over each display (dim, crosshair, size label), at a window level above other apps **[unverified]**. Or hand selection to the system picker, `SCContentSharingPicker` **[known it exists on macOS 14; look and fit for a hotkey flow unverified]**. Whether using the picker avoids the Screen Recording grant is also unverified.
- "Click a window" needs window hit-testing. CUSTOM and unverified.
- Prototype: a simple overlay, labelled approximate.

**Recording state**
- **CUSTOM state, no new component.** It reuses the collapsed island, a text button for Stop, and the error and reminder emphasis treatment. Words are `ux`'s.
- **Timer:** `Text(date, style: .timer)` counts up from a start date **[known]**. Use `.monospacedDigit()` so the width stays still. Don't announce each second to VoiceOver. Give the element a steady label and let the user query the time **[guidance; behaviour unverified]**.
- The red dot is on the ban list. Show the word and a tone token (name: recording tone). Draw no dot.
- **Do not imitate the system indicators** and don't hide them. macOS draws its own screen-recording indicator and, while dictating, the orange microphone indicator **[known they exist; look unverified]**.
- The island and the banner must not appear in the video. `SCContentFilter` can exclude windows **[known]**. `NSWindow.sharingType` exists, and its effect with ScreenCaptureKit is **[unverified]**.
- Capture API: ScreenCaptureKit is the route. Writing straight to a file with `SCRecordingOutput` arrived with a newer macOS (I recall 15). At the macOS 14 minimum the app may need to write the file itself **[unverified]**. Whether Record captures audio is not stated (open question 5).
- The menu bar item needs a recording form, a third form after 01 3.1's resumed and paused.
- Stopping by keyboard: only a global hotkey is live while the user's app has the keyboard (`AGENTS.md`). Open question 5.

### 3.6 Note card additions

| Part | Native choice | Label |
|---|---|---|
| Header, "Saved to {Project}" with a chevron | `Menu` with a label of "Saved to" (secondary), the project name (primary) and the menu indicator (`.menuStyle(.borderlessButton)`, `.menuIndicator(.visible)`) | known |
| Menu items | `Button`s listing projects, with no check mark, because the header already names the current one. A `Picker` in a menu may draw a check **[unverified]**. | known |
| A native menu opened from a non-activating panel | Opens, takes arrows, Return and Esc, and gives the keyboard back to the field on close: **[unverified]**. Which theme it draws in: see 2.3. | unverified |
| Fallback if that fails | An inline project list in the card, reusing the panel's Projects list (01 2.5). No new component. | |
| Chevron or word | The chevron is the standard cue for a pull-down and is functional. The alternative is a word, which costs width and a word of the 16. `ux` and `ui` decide whether it earns its place. | |
| Choosing another project | Moves this item only (00 section 11 assumption). | assumed |
| Key hint | CUSTOM key cap (02 section 4). Written name for Return and Esc, glyphs for modifiers (Q8). The reference shows one hint at a time. 01 shows three. `ui` follows 01's copy. | CUSTOM |
| Thumbnail | `Image` scaled to fit, clipped, with an edge token. Frame and Image kinds. Text shows the quote, Build shows changed files, Note shows none (00 section 11 assumptions). | known |
| Microphone button | `Button` in plain or borderless style. Icon: the system has a microphone symbol **[known]**. Or a word. Needs `accessibilityLabel` and a `.help` tooltip either way **[known]**. It must not take focus from the note field. | known |

Icon or word for the microphone (`ux` and `ui` decide):
- Icon: it stays small while the field is narrow, and it is a functional mark, not a decoration. Cost: it is the one symbol on the island besides the chevron.
- Word: the island is icon-free. Word cost, using 01's count of 15 of 16: "Dictate" makes 16 of 16. The reference's placeholder "Why this?" is 2 words against "Add a note" at 3, which gives one back.

**Dictation, what I know.**
- **System Dictation already works in a standard text field** when the user has turned it on in Keyboard settings. The user starts it with the system shortcut and text arrives in the field **[known]**. It needs no mic button and no Speech Recognition permission from Annote. Costs: it is not discoverable, the shortcut is the user's, and its behaviour inside a non-activating panel is **[unverified]**. I know of no documented API to start it from a button **[unverified]**.
- **Own recogniser:** the Speech framework, `SFSpeechRecognizer`, on macOS since 10.15 **[known]**. `supportsOnDeviceRecognition` and `requiresOnDeviceRecognition` exist **[known]**. **Which languages and macOS versions offer on-device recognition, and whether models must first be downloaded, I do not know [unverified].** A newer on-device speech API arrived with macOS 26 (I recall) **[unverified]** and is not available at the macOS 14 minimum.
- **Local-first.** Without on-device recognition the default is to send audio to Apple's servers **[known as the framework's default]**. That breaks "no network calls except Figma" in `AGENTS.md`. So on-device must be required. If the owner's language lacks it, the mic is disabled and says why.
- **Two permissions**, Microphone and Speech Recognition, each with its own usage string we write **[known]**. macOS draws the prompts. The prototype shows a labelled placeholder in the native set, plus our two strings as text. The strings are `ux`'s. 01 4.8 has only the Automation string.

| State | Native fact | Label |
|---|---|---|
| Not available (no on-device support for the language, or no mic) | Control disabled with a reason (`supportsOnDeviceRecognition` false) | known |
| Ready | Button idle | |
| Asking | The system prompt is on screen. The card may lose the keyboard. The ~8 s empty-card release must pause. | unverified |
| Denied | Button disabled, reason shown, and a route to the Privacy and Security panes (names vary by OS version) | known |
| Listening | Button shows an on state. macOS shows its orange microphone indicator. Partial text arrives in the field (`shouldReportPartialResults`). The text is the user's, not counted in word budgets. | known |
| Finishing | The final result replaces the partials | known |
| Nothing heard, or error | A status line. The field keeps what it had. | |
| Stopped | By the button again. Esc and Return while listening: `ux` decides. | |

Reduced motion: no pulsing. A static on state.

### 3.7 Context menus and dialogs, and how they look in each theme

All are system-drawn. The prototype draws lookalikes, labelled.

| Thing | Look, in both themes **[known qualitatively]** | Prototype scope |
|---|---|---|
| Context menu, menu bar menu | A translucent material (pale in light, dark translucent in dark), rounded corners. The hovered row fills with the accent colour. Hairline separators. Submenu arrow, right-aligned shortcut glyphs, check mark on a selected item. Dimmed when disabled. Newer macOS may add leading icons to many menus **[unverified]**. | Native, flips with the toggle |
| Popover | The same kind of material, with an arrow toward its anchor | Native |
| Sheet | Attached to the window's title bar, material background | Native |
| Alert or confirmation | App icon, bold message, informative text, buttons in a row, the default button accent-filled and answering Return, Cancel answering Esc. Layout varies by OS version **[unverified]**. Annote has no app icon yet (gap). | Native placeholder |
| Menu opened from the island | See 2.3 | Island, plus one review state |
| Tooltips (`.help`) | Small system tooltip | Optional |

---

## 4. Icons in native windows

Departure to report: `AGENTS.md` Language bans decorative symbols (including ✓ ✕ ● ○ ＋ ▾). The owner has **not** decided icons in native windows. The coordinator's rule: the island stays icon-free except two functional marks (the project menu chevron and the microphone), each only if `ux` and `ui` agree. In native windows standard icons may be used where they earn their place. `ux` and `ui` decide. The table gives facts only.

| Place | macOS convention | Can a word do the job? | Cost of each choice |
|---|---|---|---|
| Sidebar, "All projects" row | Apple's sidebars put a symbol before each row **[known]** | Yes | Word only: the left edge is ragged next to project rows that carry thumbnails. Icon: one symbol to draw and label. |
| Sidebar, project rows | The thumbnail is the mark | n/a | Needs a placeholder for a project with no image |
| Sidebar bottom actions (New project, Hand off, Settings) | A plus for add is conventional **[known]**. Hand off and Settings have no standard mark. | Yes | Words are the clearest here. The plus is a banned character, though the owner's reference uses one. |
| Sidebar toggle in the toolbar | The system draws it **[known]** | No. It is system chrome. | Removing it is unverified. Keep it. |
| The view switches | Toolbar segments show text or icons. Finder uses icons, Safari text. **[known]** | Yes | Words only: nothing extra to label. Icons repeat the words and need accessibility labels and tooltips. |
| Search field | The system draws the magnifier **[known]** | n/a | Hiding it is unverified. Keep it. |
| Toolbar buttons | Icon with a tooltip, or a title-only label (`.labelStyle(.titleOnly)`) **[known]** | Yes | Text-only toolbar buttons: unverified on macOS 14 |
| Timeline dot and line | A drawn shape, not a symbol | n/a | Structural. Say it is a shape, not the banned ● character. |
| Menu bar item | Needs an image or text **[known]**. A template symbol, tinted by the system, is conventional. | Yes, text works with `NSStatusItem` **[known]**. `MenuBarExtra` with text: unverified. | Text costs menu bar width, which is scarce on notched Macs. An image needs a mark designed (none exists). |
| Menu bar menu items | Text, with no icons required **[known]** | Yes | None |
| Settings window | `TabView` in a Settings scene draws an icon per tab **[known]**. A text-only tab: unverified. A single grouped `Form` needs no icons. | Yes | Two panes (01) need a segmented switch at the top, a sidebar, or icon tabs. Q6. |
| First-run window | Apple's first-run windows often show the large app icon **[unverified, from memory]** | Yes | The app icon does not exist yet. A text-only window works. |
| Context menus | Text, with optional icons | Yes | None |
| Island: project menu chevron, microphone | See the coordinator's rule above | Yes: nothing, or "Dictate" | See 3.6 |

Notes for `ui`:
- Icon-only controls need an accessibility label and a tooltip **[known]**.
- SF Symbols cannot be loaded in a standalone HTML file. Draw plain SVG stand-ins, labelled approximate, or use words. The licence terms for reproducing the symbols outside an Apple-platform app: **[unverified]**.

---

## 5. The ten open questions from 02, answered

All **[coordinator answer, assumed]**.

| # | Question | Answer | What `ui` does |
|---|---|---|---|
| 1 | macOS version and look | The owner's installed macOS is not known to the project. Assume the **macOS 14 look** (the app's minimum), built from swappable tokens. **Do not assume the newest glass look.** Ask the owner which macOS they run. | Tokens for: sidebar inset, window and card radii, control shape and height, toolbar style, material and its solid fallback. The references may show a newer look. Do not match them pixel for pixel. |
| 2 | Accent | Follow the system accent for native controls. Fix any custom colour. The island uses its own fixed emphasis. | Native set: an accent token that stands for "the user's accent", shown as the default blue. Custom colours (timeline dot, canvas dots) get a fixed hue with a light and a dark value. Island: a fixed emphasis token. |
| 3 | Island fill | Solid near-black, matching the notch, so both presentations match. `ui` may show a material variant only if cheap. | One island fill token. The notch is the same black as the hardware. Check the island's edge and shadow on both wallpapers. |
| 4 | Week stepper | Words, "Earlier" and "Later". No chevrons. | Two text buttons. Also used in Hand off (3.4). |
| 5 | Menu bar item | `ux` proposes, `ui` draws. It must draw something. | Show the item in each menu bar tint (2.3). Needs three forms: resumed, paused, recording. |
| 6 | Settings: one pane or two | `ux` decides. It proposed General and Projects. | If two: the Settings `TabView` expects icons (section 4). Alternatives: a segmented switch at the top, or one scrolling `Form`. |
| 7 | Library at login | `ux` decided: opens on launch unless open at login is on. | Nothing to draw. |
| 8 | Key caps | Written name for Return and Esc, a glyph for modifiers. | Caps read "Return", "Esc", "Space" and glyphs for ⌘ ⌃ ⌥ ⇧. 01 counts a written name as a word and a glyph as none. |
| 9 | First run | `ux` decided: the first-run window only names the project. Permissions are asked at first use. | The window holds a name field and the shortcut line (01 4.2). Prompts are placeholders. |
| 10 | Hotkey recorder | Built in the app, no package. | CUSTOM control: click, listen for the next combination, show key caps, clear. States are in 01 3.13. Global registration is a Carbon call (`HANDOVER.md`). |

The word counts in 01 do not change with the rename. "Annote" and the earlier name are each one word.

---

## 6. Token categories (names only, no values)

`ui` defines the values in the first prototype file. I will record them when asked. Structural groups are shared across scopes. Colour groups come in three kinds: **N** = native, a light set and a dark set; **I** = island, one fixed set; **D** = desktop backdrop.

**Scope and review controls**
- Scope names: native, island, desktop. Review controls: native theme, desktop wallpaper, note card light variant (review only).

**Colour, native (N)**
- Surfaces: window, content, sidebar, toolbar, control, text field, card, popover, menu (approximation), sheet, alert (approximation).
- Text: primary, secondary, tertiary, quaternary, placeholder, disabled, link, on-accent.
- Lines: separator, window edge, card edge, thumbnail edge.
- States: accent, selection (key), selection (inactive), sidebar selection, focus ring, destructive or error, positive status text.
- Key cap (native).
- Library: timeline line, timeline dot, canvas background, canvas dot, project card edge, cluster title, cluster count, thumbnail placeholder (pending, no image), floating switch (track, selected, unselected, edge).

**Colour, island (I)**
- Surfaces: notch fill, island fill, raised surface in the card, note field, button fill (bordered), thumbnail edge.
- Text: primary, secondary, tertiary, placeholder, disabled.
- Lines: separator, focus ring.
- Emphasis, error, reminder, recording tone.
- Key cap (island), project menu (approximation), banner (track, selected, hint), area-selection overlay (dim, outline, size label).
- Note card review-only light variant: its own small set, labelled.

**Colour, desktop (D)**
- Wallpaper light, wallpaper dark, menu bar strip tint (light, dark), system placeholder (permission prompt, picker, recording indicator).

**Type**
- The roles from 02 section 12, plus: date label, count (monospace), card title, cluster title, key cap label, timer (monospaced digits), banner hint.

**Shape**
- Radii: window, sidebar inset (zero under the macOS 14 look), control, card, thumbnail (sidebar, card, timeline), key cap, island, notch bottom corners, floating switch, popover, menu. Swappable per macOS look.
- Thumbnail sizes: sidebar, card, timeline, cluster (Big picture).

**Materials** (each with a solid fallback)
- Sidebar, window, popover, menu, sheet, island solid, notch solid.

**Spacing, control heights, elevation** (window shadow, card, floating switch, island), **motion** (state change spring, view-switch cross-fade, zoom, banner, reduced-motion substitutes).

**Canvas**
- Dot spacing, dot size, cluster spacing, zoom steps (Close-up, Big picture).

---

## 7. Issues: rule breaks and mismatches

1. **Icons in native windows** break `AGENTS.md` Language (decorative symbols). Not decided by the owner. Fix: report it. `ux` and `ui` choose icon or word per place using section 4. Keep the island icon-free except the two marks, each only if both agree.
2. **Settled by the owner's two zoom screenshots (PRD 5.8):** the top control is a four-stop zoom slider, a different control from the Timeline and Themes switch at the bottom. The text below is the earlier reading.
   **The reference has two switches** for what looks like one state: a top switch (Close-up, Big picture) and a bottom one (Timeline, Themes). 00 section 12 pairs Close-up with the timeline and Big picture with themes. Two controls for one state duplicates. Fix: assume one control until the owner says otherwise. The top control's black bar may be a slider between two zoom levels, which would make it a different control from the bottom one.
3. **00 and 01 disagree on project activation.** 00 section 10 says project switching happens in the Library as well as in the panel title. 01 section 2.7 says viewing a project in the Library does not make it active. Fix: `ux` settles it. It changes whether the sidebar selection is a view or a switch.
4. **Search scope.** 01 puts "All projects" and each project in a scope control beside Search. The reference uses the sidebar as the scope. Fix: use the sidebar and drop the second control, unless `ux` has a reason to keep it.
5. **Empty-card release versus dictation.** `AGENTS.md`: an empty card hands the keyboard back after about 8 s. While listening, or while a permission prompt is up, the card is empty and would release mid-sentence. Fix: the timer must pause during asking and listening. `ux` writes the rule.
6. **Dictation versus local-first.** Server-based recognition breaks "no network calls except Figma". Fix: require on-device recognition, and disable the mic with a reason where it is not available for the owner's language.
7. **Record's phase is unsettled.** The brief puts Record in scope. 00 section 13 records the owner saying Video moves to a later phase (not yet sent to design). I followed the brief. Fix: confirm the phase.
8. **Hand off has no size cap** (3.4). A large project could be tens of thousands of characters. Fix: `ux` decides a cap or a size shown beside the count.
9. **01 predates the new scope.** It has no copy, states or word budgets for Record, Hand off, Themes, dictation, the capture banner, the project menu, or the Library as redefined by the references. Fix: `ux` updates it. I have not edited it.
10. **Timeline entry title has no data source.** The reference groups artifacts under a titled moment with a count. Annote items have titles, but no day or moment has one, and the app writes no titles (no model in v1). 01 groups by week then day. Assumption: one entry per day, titled by its date and item count, with no invented title. `ux` settles it.
11. **Paths.** Comments and 01 4.7 show `~/Annote/...`. Fix: `ui` keeps the path as data in one place so it is one change.
12. **02's advice to force dark app-wide is withdrawn** (section 2.2). Anything built from 02 section 10 would turn every window dark.
13. **A light native window can sit beside the dark island.** Not a rule break. 00 section 9 names it as a risk to check in the prototype.
14. **The note card is dark, and the review-only light variant is not the decided direction.** Label it and keep its tokens apart (2.5).

---

## 8. Gaps: what is missing, with the reuse-first check

Checked first: the 02 map, 01, the references, and the native SwiftUI and AppKit set from memory. No project code exists. There is no design system to reuse from.

| Thing | Existing options checked | Why short | What it needs | Reuses |
|---|---|---|---|---|
| Floating view switch | Standard segmented `Picker`, toolbar `.principal` | Cannot be styled into the reference's pill | A custom pill with segmented-control accessibility | The standard `Picker` in the toolbar is the first choice. The floating look is optional. |
| Timeline dot and line | `List`, `LazyVStack` | No standard timeline | A drawn dot and a line that joins between rows | Item row text, thumbnails |
| Project card | `GroupBox`, `Button` | No standard card | Image, name, count, keyboard focus | `Button` in plain style, the sidebar thumbnail source |
| Big picture canvas | `LazyVGrid`, `ScrollView`, `Canvas` | No standard zoomable canvas of clusters | Layout, zoom, keyboard, VoiceOver | Timeline thumbnails, a `List` fallback |
| Capture banner | Island collapsed state, segmented `Picker` | No standard bar | A small dark container | The segmented `Picker`, island text styles |
| Area-selection overlay | System picker | Unverified fit for the hotkey flow | Dim, crosshair, size label, Esc | None |
| Recording state | Island collapsed state, error emphasis | No standard recording state | Timer, Stop, tone | Collapsed island, text button |
| Dictation control and states | `TextField`, system Dictation | The button and eight states are new | See 3.6 | `TextField`, `Button`, status line |
| Hand off | Popover, sheet, split button | Nothing combines a scope, count and Copy | Popover contents (3.4) | Summary's week stepper, the Copy button states |
| Theme actions | Context menu, `RenameButton` | The theme model is new | Add, rename, remove, delete | 01's project-creation pattern and Delete with Undo |
| Project thumbnail source and placeholder | None | Not defined | A rule, and a placeholder | Item images |
| App icon and menu bar mark | None | Neither exists. Alerts, prompts and the first-run window show the app icon. | A design from `ux` and `ui` | None |
| Key caps, hotkey recorder, week stepper | In 02 | Already recorded | | |

---

## 9. Open questions (best assumption in brackets)

1. **Which macOS version and which language does the owner use?** Both decide dictation and the look. [macOS 14 look. Language unknown, so dictation is shown as possibly unavailable.]
2. **One switch or two** (Close-up and Big picture, Timeline and Themes)? What is the thin black bar? [One control.]
3. **Can the owner move clusters by hand?** Can an item be in more than one theme? Where do unthemed items show, and what does Big picture show with no themes? [Not movable. One theme per item. Unthemed items are only in Close-up. An empty Big picture shows a plain empty state.]
4. **Where does a project's thumbnail come from?** [The newest item with an image, else a plain placeholder.]
5. **Record:** audio or not, maximum length, how to stop by keyboard, and the phase (issue 7). [No audio. Stop is a button, and the global hotkey again.]
6. **Hand off:** size cap, order and separator, and whether it means the bundle or 00 section 13's frame paste. [The bundle. Nothing capped yet.]
7. **Does choosing a project in the Library make it active?** (issue 3) [No, as in 01.]
8. **Does the menu opened from the note card draw dark or light?** Needs a Mac in light mode. [Dark in the prototype, with one review state in light.]
9. **Microphone in the island: icon or word "Dictate"?** [`ux` and `ui` decide. The icon needs both to agree.]
10. **Theme delete: Undo or confirmation?** [Undo.]
11. **Does Annote have a Dock icon?** It affects key equivalents and the app menu (3.1). [None, as in 01.]
12. **Folder name in paths:** `~/Annote/`? [Keep one data string. Change after the owner judges the prototypes.]

---

Nothing was edited or deleted. This is the only file I wrote.
