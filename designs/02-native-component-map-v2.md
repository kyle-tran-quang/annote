# Annote: native component map, version 2

**This file replaces `02-native-component-map.md` and `02b-native-component-addendum.md`. Use this one only.** Where either old file disagrees with this one, this one is right. Both old files are left on disk, unedited.

Written 2026-12-08 by the design-systems agent, for the `ui` agent. Design only. No Swift exists and none is written here.

Labels:
- **[known]** general platform knowledge I am confident about.
- **[unverified]** from memory, or it depends on the OS version, the language or a real device. Check on a real Mac before treating it as fact.
- **CUSTOM** no standard native equivalent. `ui` has to define it.
- **[decided]** the owner or the coordinator said it. **[assumed]** an inference, cheap to flip.

I had no Mac and made no network calls. Every platform fact is from memory of Apple's frameworks and Human Interface Guidelines (HIG). I give no hex, alpha or pixel values, because I am not sure of any. `ui` defines values and must not claim they equal the system's.

---

## 1. What this file builds on

| # | Decision | Effect here |
|---|---|---|
| 1 | Name is **Annote**. [decided] | Applied in 02 and 02b. |
| 2 | Island, notch and everything that drops from them are always dark, in both macOS themes, over any desktop. Every standard macOS window and menu follows the macOS theme. [decided] | Section 3. 02 section 10 ("dark only, forced") is withdrawn for native windows. |
| 3 | Video is a later phase. [decided] | Nothing about it is designed here. |
| 4 | In scope: Hand off (Copy only), Themes, voice dictation, project menu in the note card, window snap, menu bar item, Library. [decided] | Sections 5 to 9. |
| 5 | Figma: no keystrokes to Figma, no Accessibility for Figma. The hotkey takes a screenshot and attaches the link from the clipboard. REST API and token are open. [decided, REST open] | Section 5.4. |
| 6 | Island has no icons except two functional marks (project chevron, microphone), each only if `ux` and `ui` agree. Native windows may use standard system icons where they earn their place. [assumed, the owner has not ruled] | Section 10. Reported as a departure. |

**Video: later phase.**

The ten earlier questions and their answers, recorded. These came from the coordinator, not the owner:
1. **macOS look:** build the macOS 14 look from swappable tokens. Do not assume the newest look. Ask which macOS the owner runs.
2. **Accent:** native controls follow the system accent. Custom colours are fixed. The island has its own fixed emphasis.
3. **Island fill:** solid near-black, matching the notch.
4. **Week stepper:** words, "Earlier" and "Later". No chevrons.
5. **Menu bar item:** `ux` proposes, `ui` draws. It must draw something.
6. **Settings panes:** `ux` decides.
7. **Library at login:** opens on launch unless open at login is on.
8. **Key caps:** written name for Return and Esc, a glyph for modifiers.
9. **First run:** the window only names the project. Permissions are asked at first use.
10. **Hotkey recorder:** built in the app. No package.

---

## 2. Audit: does a design system exist?

**No. There is still no design system in this project.**

Checked (2026-12-08):
- Glob of every file. Glob for `json, css, scss, fig, sketch, swift, yml, yaml, mdx, svg, xcassets`: no files. No token file, no Swift, no Storybook, no Figma or Sketch file.
- Grep (case-insensitive) for "design system", "design token", "Storybook", "tokens.json", `figma.com/design`, outside `designs/prototypes/`: only `designs/01-ux-direction.md`, the two old maps, `wireframes/app.js` (a fake `EXAMPLE` link) and the four agent files. None defines anything.
- `wireframes/index.html` has one `:root` with five variables and hard-coded everything else. It is a light, hand-drawn sketch, not a source of tokens.
- I did **not** open `designs/prototypes/`, as instructed. I cannot say what it defines, so it is not a system I have verified.
- I did not query Figma. No real Figma link exists.

What exists is rules and references:

| Source | What it gives |
|---|---|
| `PRD.md` (newer than `AGENTS.md`, wins for the product, the owner has not seen it) | Scope, features, word budgets (sec 9), what is unverified (sec 12) |
| `designs/00-decisions-and-patterns.md` sec 9 to 12 | The owner's answers, in their words |
| `designs/01-ux-direction.md` | Flow, states, copy. Predates this scope (issue 9) |
| `designs/references/*.png` (six, from the owner's separate app Margin) | Structure and feel only |
| `AGENTS.md` (older) | Non-negotiables, interaction model |

About the references: they show the owner's real work. Never reproduce their text, thumbnails, project names or the user name. Use invented content. Do not copy their pixel sizes.

Rules that bind the visuals:
- No decorative symbols. Banned: check marks, crosses, dots as symbols, plus signs, triangles, emoji (`00` sec 5, PRD sec 9). The island has no icons except the two marks in decision 6.
- Key hints use the key's own name, in a key cap.
- The island never steals focus. It is a non-activating panel. No modal from a reminder.
- Word budgets: collapsed 4, hover 22, note card 16, drag over 4, reminder 20, errors 12 to 20, panel title plus tabs plus footer 24 or fewer (PRD sec 9).
- The Inbox tab and its count exist only when the Inbox has items.
- "Be as close to SwiftUI as possible" is read as a style constraint: one direction, native controls.
- No third-party runtime dependencies without discussion.

**Verdict:** nothing to reuse. "The system" for the prototypes is the platform's native one, mapped below. `ui` defines the CSS custom properties.

---

## 3. Appearance: always-dark island, themed native windows

### 3.1 The rule

| Scope | What is in it | Appearance |
|---|---|---|
| **Island** | Notch, island, collapsed, hover, note card, panel, selection and capture banner, drag over, reminder, errors, and anything that grows out of them | Always dark. Fixed tokens. Same in both macOS themes and over a light or dark desktop. |
| **Native** | Menu bar menu, Library, Settings, first run, and the popovers, sheets and context menus those windows open | Follows the macOS theme. A light set and a dark set. |
| **System** | Permission prompts, file pickers, alerts, the menu bar strip, the screen-recording and microphone indicators | Drawn by macOS. Not ours. The prototype shows labelled placeholders. |

A light system prompt can appear over the dark island. That follows from the owner's rule. It is not a bug. `00` sec 9 lists a light window beside the dark island as a risk to check.

### 3.2 How a SwiftUI and AppKit app keeps one panel dark while the rest follows the system

1. **Do not set `NSApp.appearance`.** Leave it nil. Every window then follows the system and redraws live when the theme changes, including Auto by time of day **[known]**.
2. **Island panel: set the panel's own appearance** to `NSAppearance(named: .darkAqua)` **[known]**. Views in that window resolve semantic colours and draw AppKit controls (text field, caret, selection, buttons, segmented control) in dark. No other window is touched.
3. **Island root view: `.preferredColorScheme(.dark)`.** Whether it has any effect on a view hosted in a custom panel, outside a SwiftUI scene, is **[unverified]**. Set both and test. Rely on the panel appearance. `.environment(\.colorScheme, .dark)` may not recolour AppKit-backed controls **[unverified]**.
4. **Library, Settings, first run: set nothing.** No appearance, no preferred colour scheme **[known]**.
5. **Colours.** Native: system semantic colours and hierarchical styles (`.primary`, `.secondary`, `.tertiary`, `.quaternary`; `labelColor`, `separatorColor`, `windowBackgroundColor`, `controlAccentColor` and so on) **[known names]**. Custom colours (timeline line and dot, canvas dots, card edge) are asset-catalog colour sets with a light and a dark variant **[known]**. Inside the dark panel a colour set should resolve to its dark variant **[expected; unverified]**, but island colours are best fixed values anyway. The **notch fill must be fixed**: it has to match the hardware black **[known reasoning]**.
6. **Materials.** Native windows use system materials, which follow theme and wallpaper. Reduce Transparency makes them opaque **[known settings; exact results unverified]**. The island is solid, so neither setting touches it.
7. **A menu or popover opened from inside the island** (project menu, right-click on a panel row): whether it draws in the panel's dark appearance or the system's is **[unverified]**. It needs a Mac in light mode to settle.
8. Not under our control: the menu bar strip tint (it adapts to the wallpaper), system prompts, pickers, alerts **[known]**.

### 3.3 What macOS draws, and what the prototype shows

| Thing | Theme it uses | Prototype |
|---|---|---|
| Menu bar menu (`MenuBarExtra` menu style), a system menu that cannot be restyled **[known]** | The system's **[expected; unverified]** | Lookalike in the native set, labelled "system menu, approximation" |
| Menu bar strip and the item's mark | Tinted by the wallpaper as well as the theme **[known it adapts; exact rule unverified]** | Tie the strip tint to the **desktop** toggle, not the native theme toggle |
| Prompts: Screen Recording, Accessibility, Automation, Microphone, Speech Recognition (and possibly clipboard, see 5.4) | System. They carry the app's name and icon and our usage strings **[known]** | One labelled placeholder per permission, with our usage string as text. Draw no fake prompt. |
| Folder picker, alerts, the system window picker | System | Labelled placeholder |
| Orange microphone indicator while dictating, screen-recording indicator | System **[known they exist; look and place unverified]** | Labelled placeholder in the menu bar strip. Never imitate or hide them. |
| Menu from the island | **[unverified]** (3.2, item 7) | Dark by default. One review state in light. |

### 3.4 How system colours differ between themes

Principles only, no values:
- **Do not invert.** In light, content areas (lists, text fields, detail pane) are lighter than the window chrome. In dark they are darker **[known]**.
- Text hierarchy is made of transparency of one base colour, near-black in light and near-white in dark **[known principle]**.
- Separators are thin and translucent. Window background is grey in both, never pure white or black **[known]**.
- Default button and key-window selection: accent fill, white text. Inactive window selection: grey **[known]**.
- Dark windows have a hard-to-see shadow. A thin light edge helps. Light windows have a soft shadow and little edge **[known qualitatively]**.
- The accent is the user's pick. Graphite makes controls grey. Custom colours do not follow it **[known]**.

### 3.5 How `ui` models it in CSS

Names are illustrative. `ui` chooses them.

1. **Three scopes:** native windows, the island, the desktop backdrop with its menu bar strip.
2. **Native tokens are declared twice** (a light set, a dark set, same names) under two selectors, for example a theme attribute, on a native-window scope. **Island tokens are declared once**, with no theme selector, under a different prefix.
3. **Custom properties inherit.** An island element inside a themed ancestor would pick up native values. Prevent it: put the theme attribute on each native window (or on a layer holding only native windows), never on `body` or the desktop. The island declares every property it reads on its own root. It never reads a native name.
4. **Shared components** (item row, Copy button, key cap, text field, segmented switch) read role-named aliases. Each scope maps the aliases to its own set. Write each component once.
5. **`color-scheme`** is set per scope: matching the theme on each native window, `dark` on the island **[known CSS]**. Inputs, carets and scrollbars then match. Use `prefers-color-scheme` only to choose the toggle's starting position. The toggle is the source of truth.
6. **Review controls, independent:** (a) native theme, light or dark, flips native windows only. (b) desktop, light or dark wallpaper, swaps the backdrop and strip tint. A real Mac can pair either theme with either wallpaper. (c) the note card's review-only light variant, off by default, labelled "review only, not the decided direction", with its own small token set that must not leak into the island set.
7. **A check `ui` can run:** after flipping (a), every computed colour inside the island is unchanged. After flipping (b), only the backdrop and strip change.
8. **Contrast.** Translucent native surfaces get checked in two themes over two wallpapers to WCAG AA. The solid island gets one check per wallpaper for its edge and shadow in island mode.
9. **Thumbnails are content.** Do not theme them. Give cards and thumbnails an edge token so a light image does not dissolve into a light window, or a dark one into a dark window.
10. **Lookalike system pieces** (menus, popovers, alerts, prompts) are labelled as approximations.

---

## 4. The island

**Container** [known unless noted]
- `NSPanel`, style mask `.borderless` and `.nonactivatingPanel`, SwiftUI inside `NSHostingView`.
- A borderless window refuses to become key. The subclass overrides `canBecomeKey` so a field can take typing. Whether typing works without the previous app losing its caret is the first spike, **[unverified]** (PRD sec 12).
- Level above the menu bar, all Spaces, over full-screen apps: the level and collection-behavior APIs exist. The result over full-screen apps **[unverified]**.
- Transparent window so SwiftUI draws the shape. The shadow may need refreshing when the size changes **[unverified]**.

**Two presentations, same content**

| | Notch | Island |
|---|---|---|
| Position | Flush to the screen top, merging with the notch | Floating pill with a gap |
| Fill | Solid black, not a material. Any grey or translucent fill shows a seam. | Solid near-black [decided] |
| Shape | Square top, rounded bottom corners (`UnevenRoundedRectangle`, macOS 14) **[known]**. Concave ears that blend into the notch have no standard shape: **CUSTOM**. | `Capsule` or continuous `RoundedRectangle` **[known]** |
| Shadow | None needed | Soft, because it floats |
| Content | Not under the physical notch. Left and right areas come from `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` **[known]**. Wider states may span below. | Free layout |

- Notch size differs by model. No numbers **[unverified]**. Any notch size in the prototype is approximate and says so.
- Choose per display from `NSScreen.safeAreaInsets.top > 0`, with a manual override **[known API, per `AGENTS.md`]**.

**States**

| State | Native choice | Notes |
|---|---|---|
| Collapsed (4 words) | Text only. **CUSTOM.** No standard status text at the notch. | Beside the notch in notch mode |
| Hover (22 words) | SwiftUI `onHover`, or an AppKit tracking area with the "active always" option (the app is not active) **[known]** | `onHover` in a non-key panel **[unverified]** |
| Selection and capture banner | Section 6 | |
| Drag over (4 words) | `.onDrop` or `.dropDestination` with an "is targeted" flag **[known]**. Drag onto a collapsed non-activating panel from another app **[unverified]**. | Drop highlight is CUSTOM, drawn inside the island fill |
| Reminder (open in PRD) | Text and buttons in the island fill. **CUSTOM.** Native alerts are modal, and no modal from a reminder. System notifications are another surface with their own permission **[known]**. | Keep as one state with no setting, removable |
| Errors (12 to 20 words) | Text and buttons in the island fill. **CUSTOM.** | A fixed error tone token. Colour never carries the meaning alone. |
| Card without the keyboard ("Click the note to type") | Same field in the inactive look. Standard controls go grey when their window is not key **[known for standard windows]**. Whether a non-activating panel gets the same **[unverified]**. | Show the inactive look on purpose |

- Grow and shrink between states: SwiftUI springs `.smooth`, `.snappy`, `.bouncy` (macOS 14) **[known]**. Keeping the panel frame in step with the content during animation is a rough spot **[unverified]**. Reduced motion: `accessibilityReduceMotion` **[known]**.
- VoiceOver announcements from a panel the user did not focus **[unverified]**. Flag it in the prototype notes as untested.
- Hot corner: the island shows "Click the note to type." when the user typed in the last 2 seconds. Detection itself is not drawn. It is a settings and behaviour item (PRD 5.1).

---

## 5. The note card

### 5.1 Parts

| Part | Native choice | Label |
|---|---|---|
| Header: "Saved to {project}" with the project as a menu | `Menu` with `.menuStyle(.borderlessButton)` and `.menuIndicator(.visible)`. Label: "Saved to" in secondary, the project in primary. | known |
| Menu items | `Button`s listing projects. No check mark: the header already names the current one. A `Picker` inside a menu may draw one **[unverified]**. | known |
| Project menu in a non-activating panel | Opens, takes arrows, Return and Esc, and returns the keyboard to the field on close. | **[unverified]** |
| Fallback if that fails | An inline project list in the card, reusing the panel's project switcher. No new component. | |
| Chevron or word | The chevron is the standard cue for a pull-down and is functional. A word costs width and one of the 16 words. `ux` and `ui` decide whether the chevron earns its place. | |
| Choosing another project | Moves this item only [assumed] | |
| Key hint, one at a time ("esc" while empty, "return" while typing) | **CUSTOM** key cap. Menus show shortcuts as plain glyph text. SwiftUI has no key cap view. Written name for Return and Esc, glyph for modifiers [decided]. | known |
| Thumbnail (Frame, Image) | `Image` scaled to fit, clipped, with an edge token. Text shows the quote, Build shows changed files, Note shows none [assumed]. | known |
| Attached Figma file name | `Text` in secondary, `.lineLimit(1)` and `.truncationMode(.middle)` **[known]**. Plus a way to remove the link. The name comes from the link's file-name slug. How much of the name a link carries is **[unverified]** (PRD sec 12). | See 5.4 |
| Note field | `TextField` with `@FocusState`, `.plain` style on the island fill. `.onSubmit` for Return. | known. Focus in a non-activating panel **[unverified]** |
| Esc, ⌘Return | `.keyboardShortcut(.cancelAction)` and `.keyboardShortcut(.return, modifiers: .command)`, or `.onExitCommand`. Live only while the panel is key, which matches the rule that these keys apply only while the island has the keyboard. | known |
| Copy, Undo | `Button`, `.bordered`, `.controlSize(.small)` or `.mini`. Quiet variants: `.plain`, `.borderless`. | known |
| Copy confirmation | The button's own label changes. No toast, no check mark. Words are `ux`'s. | |
| Microphone | Section 5.2 | |

### 5.2 Microphone and dictation

**The control.** A `Button` in plain style beside the field. The system has a microphone symbol **[known]**. It needs an `accessibilityLabel` and a `.help` tooltip either way. It must not take focus from the note field: a click on a button in a non-activating panel without stealing key focus **[unverified]**.

Icon or word (`ux` and `ui` decide):
- Icon: stays small while the field is narrow. A functional mark, not decoration. Cost: with the chevron it is one of the island's only two symbols.
- Word ("Dictate"): the island stays icon-free. Cost: words against the 16-word budget.

**Own recogniser.** The Speech framework, `SFSpeechRecognizer`, exists on macOS since 10.15, with `supportsOnDeviceRecognition` and `requiresOnDeviceRecognition` **[known]**. I know no more than that:
- Which languages and macOS versions offer on-device recognition: **[unverified]**.
- Whether models must first be downloaded: **[unverified]**.
- Accuracy and any length limit of on-device recognition: **[unverified]**.
- I recall a newer on-device speech API (`SpeechAnalyzer`) with macOS 26 **[unverified, including its languages]**. It would not be available at the macOS 14 minimum.
- `SFSpeechRecognizer.supportedLocales()` and `isAvailable` exist **[known]**. They answer "is this language offered", not "is it offered on the device".

**Local-first.** Without on-device recognition, the framework's default is to send audio to Apple's servers **[known]**. That breaks "no network calls" (PRD sec 4). So on-device must be required. Where it is unavailable the microphone is disabled and says why.

**System Dictation** already works in a standard text field when the user turns it on in Keyboard settings **[known]**. It needs no Annote button and no Speech Recognition permission from Annote. Costs: not discoverable, the shortcut is the user's, behaviour inside a non-activating panel is **[unverified]**. I know no documented API to start it from a button **[unverified]**.

**Permissions.** Two, Microphone and Speech Recognition, each with its own usage string (`NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`) **[known]**. macOS draws the prompts. The prototype shows a labelled placeholder for each, plus our string as text. The strings are `ux`'s. If the app is hardened, the audio input entitlement may be needed. Whether it applies to a free Personal Team build **[unverified]**.

| State | Fact | Label |
|---|---|---|
| Not available (no on-device model for the language, or no microphone) | Control disabled with a reason | known |
| Ready | Button idle | |
| Asking | The system prompt is on screen. The card may lose the keyboard. The ~8 s empty-card release must pause. | unverified |
| Denied | Disabled, reason shown, route to the Privacy and Security pane (pane names vary by OS version) | known |
| Listening | Static "on" state. macOS shows its orange indicator. Partial text arrives in the field (`shouldReportPartialResults`). The text is the user's and is not counted in budgets. | known |
| Finishing | The final result replaces the partials | known |
| Nothing heard or error | Status line. The field keeps what it had. | |
| Stopped | By the button again. What Esc and Return do while listening is `ux`'s. | |

Reduced motion: no pulsing, a static on state.

### 5.3 Theme
The note card is dark [assumed, PRD sec 5.2]. A review-only light variant exists for comparison, with its own tokens (3.5, item 6c).

### 5.4 Figma flow (no keystrokes, no Accessibility for Figma)

Facts for `ui`:
- The user copies a link in Figma. The hotkey takes a screenshot and reads the clipboard once, only in response to the hotkey. `NSPasteboard` reading is **[known]**.
- **Possible system prompt.** I recall pasteboard privacy work from macOS 15.4 on: reading the clipboard without a user paste action may show a system prompt or need a setting. Whether it applies to a global-hotkey read, and on which macOS, is **[unverified]**. If it does, it is a sixth permission placeholder and a risk for the whole Figma flow. Check it at the first spike.
- Figma links with `node-id` carry the file key and a file-name slug **[known from `00` sec 13 and the MCP notes; slug completeness unverified]**. The card shows the file name so a stale link is visible. The card also needs a state with no link attached and a way to remove one. Copy and layout are `ux`'s.
- **REST API and token: open and removable.** If kept: Settings has a Figma section with a `SecureField` **[known]**, stored in Keychain, with states Empty, Checking, Saved, Rejected, No connection (01 sec 3.13). The island has errors "Add token" and "Replace token". The Inbox has a polling status. **If dropped, all of that goes**, and the Frame comment loses size and page. Build each so it comes out cleanly. Do not design them into the Frame card.

---

## 6. Screenshot selection, window snap, capture banner

**What the selection must do** (PRD 5.3, [decided] by the owner): pointer over a window outlines it, one click saves that window. Press and drag draws an area that ignores window edges. A press that moves is a drag. A click on nothing, such as the desktop, saves nothing. Esc saves nothing. The island and note card cannot be chosen.

**Native facts**

| Need | What macOS offers | Label |
|---|---|---|
| List windows | `CGWindowListCopyWindowInfo` returns bounds, owner name, owner process, window number, layer. Order is front to back. Window titles of other apps need Screen Recording permission. | known |
| Same list, newer route | ScreenCaptureKit `SCShareableContent` gives `SCWindow` with frame, title, owning application, layer, on-screen flag. Needs Screen Recording. | known |
| Find the window under the pointer | Pointer from `NSEvent.mouseLocation`. Hit-test the list front to back, keep normal windows (layer 0), skip Annote's own windows. **AppKit uses a bottom-left origin and CoreGraphics a top-left one. Converting is a classic pitfall.** | known |
| Track the pointer | The selection overlay (below) receives the events itself. A global monitor (`NSEvent.addGlobalMonitorForEvents`) observes events and cannot consume them. | monitor known. Whether it needs extra permission for mouse movement: **[unverified]** (PRD sec 12) |
| Capture one window | `SCContentFilter(desktopIndependentWindow:)` with `SCScreenshotManager.captureImage` (macOS 14) **[known they exist]**. Whether the whole window is captured when another window covers part of it, and whether the shadow is included: **[unverified]**. | |
| The outline | **CUSTOM.** A borderless transparent window over each display, above normal windows, drawing a rounded outline over the hit window and a crosshair cursor (`NSCursor.crosshair` **[known]**). | CUSTOM |
| Drag an area | The same overlay draws a dim and a rubber-band box with a size label. **CUSTOM.** | CUSTOM |
| Over full-screen apps, other Spaces, every display | Needs the right collection behavior (`.canJoinAllSpaces`, `.fullScreenAuxiliary` exist **[known]**) and one overlay per display. Results: | **[unverified]** |
| Esc | If the overlay is key, it receives Esc. A global key monitor would need more permission **[known that key monitoring is more restricted]**. Whether a non-activating overlay can be key: | **[unverified]** |
| System alternative: window picker | `SCContentSharingPicker` (macOS 14) is a system picker **[known it exists]**. Fit for a hotkey flow and the owner's two-gesture design: **[unverified]**. | |
| System alternative: `screencapture` | `/usr/sbin/screencapture -i` runs the system's own selection **[known]**. In it, Space toggles between area and window, so it is two modes, not one selection. It gives no control over the outline. Which app is blamed for the permission: **[unverified]**. | |

**Permission.** Screen Recording, asked at first use with one line. Finding the window under the pointer needs the same grant. `CGPreflightScreenCaptureAccess` and `CGRequestScreenCaptureAccess` exist **[known]**. Whether the app must restart after the grant, and whether macOS re-asks periodically on newer releases **[unverified]**.

**Covering the menu bar.** A full-screen overlay would also cover the Apple menu. `AGENTS.md` bans a transparent window over a hot corner for that reason. This overlay exists only during selection, so it is a different case, but flag it. Esc must always leave.

**No keyboard route.** Window snap and area drag need a pointer. A keyboard-only or VoiceOver user cannot choose. This is a gap, not a decision. `ux` decides whether a key saves the frontmost window.

**Capture banner (Screenshot only)**
- CUSTOM container, a small dark bar that is part of the island. [assumed] Reuses the island's text styles.
- **One mode, so no mode switch.** A segmented control with one segment reads as a button that does nothing, and no disabled second control is drawn. **Native alternatives, in order of fit:** (1) no control, only the hint line in the island's selection state (what 01 sec 3.3 already has); (2) a plain label "Screenshot" in the same text style, clearly not a control. Leave room in the bar so a switch can return in the later phase. Copy is `ux`'s. 01 sec 3.3 needs updating for window snap.

---

## 7. The panel (opens from the island)

| Part | Native choice | Label |
|---|---|---|
| Title with project switcher | `Menu` with `.menuStyle(.borderlessButton)`, or `Picker` `.menu`. Both draw an indicator. `.menuIndicator(.hidden)` removes it on `Menu`. Without it the title needs another cue that it is a control. | known |
| Three tabs | `Picker` with `.pickerStyle(.segmented)`. `TabView` on macOS is a different, toolbar-like control and is the wrong fit. Inbox is added to and removed from the segments. | known |
| Count on the Inbox tab | `.badge()` works on list rows and tab items. I do not think it applies to a segment **[unverified]**. A count in the label is plain text. A drawn badge is CUSTOM. | |
| Note field at top | As 5.1 | |
| Timeline list, grouped by day | `List` (backed by `NSTableView`) with `.plain` or `.inset` style, `Section` headers, `.scrollContentBackground(.hidden)` **[known]** | known |
| Item row | `HStack`, `Text` with `.secondary`, `Button`. Kind is a word. **One row component serves the panel, the Inbox and the Library detail.** | known |
| Hover-revealed Copy | Not a standard row pattern. Decide whether Copy is always visible. | |
| Summary | `ScrollView` and `VStack`. `Text` renders inline markdown only, so headings and lists are built by hand. Selectable: `.textSelection(.enabled)`. Item-number citations as links: `Link` or a custom URL scheme **[unverified]**. | known |
| Week stepper | No native match. `Stepper` draws up and down arrows. **Two `Button`s, "Earlier" and "Later"** [decided]. Date range with `.monospacedDigit()` **[known]**. | CUSTOM |
| Scrolling | Overlay scrollers, auto-hide, follow the system setting **[known]** | |

Summary Copy and Hand off Copy both exist for a week and copy different things (issue 6).

---

## 8. The Library window

Follows the macOS theme (3.1). A normal window with traffic lights, resizable.

### 8.1 Window, sidebar, toolbar

| Part | Native choice | Label |
|---|---|---|
| Window | `Window` scene, single instance (macOS 13) | known |
| Layout | `NavigationSplitView`, sidebar and detail. The sidebar gets the system sidebar material. | known |
| Look | Under the macOS 14 look [decided] the sidebar runs the full window height, flush to the edge. The references show an **inset, rounded** sidebar and floating controls. I cannot tell from a still image whether that is a newer system look or custom. **Make sidebar inset, window radius and control shape tokens** (inset is zero under the 14 look). Do not match the references pixel for pixel. | unverified |
| Sidebar list | `List(selection:)` with `.listStyle(.sidebar)`. "All projects", then a `Section` of projects. Selecting is a view change. | known |
| Project row with a thumbnail | `HStack` of a clipped rounded `Image` and `Text`. A standard `Label` icon is a small symbol, not a picture. Custom row content is allowed. Row height and thumbnail size against the system "Sidebar icon size" setting: | **[unverified]** |
| Thumbnail source | Not defined. [assumed] the newest item that has an image, else a plain placeholder tone. | open |
| Bottom actions: New project, Hand off, Settings | Actions, not destinations. Buttons in `.safeAreaInset(edge: .bottom)` with a divider. Not selectable rows. Add action at the bottom of a sidebar is Apple's pattern in Notes and Reminders **[unverified, from memory]**. | known API |
| Reference's user row | **Not used.** Annote has no accounts. PRD 5.8 lists a user row (issue 7). A Settings entry takes its place. Its up-down chevron means "pop-up menu", which Settings is not. | |
| Settings entry | `SettingsLink` (macOS 14) **[known]**. 01 wants a second way in because the menu bar item can hide behind the notch. | |
| Floating plus button (All projects) | No macOS convention for a floating action button. "New project" in the sidebar bottom bar is the native route. | |
| Toolbar | `.toolbar`, `.windowToolbarStyle(.unified)`. The sidebar toggle is added by the system. Title: `.navigationTitle`. | known |
| Empty and no-match states | `ContentUnavailableView` (macOS 14). It draws a large symbol by default. A text-only form **[unverified]**. | known |

### 8.2 All projects grid

- `ScrollView` with `LazyVGrid` and adaptive `GridItem`s **[known]**.
- Project card: a `Button` in plain style holding an image, a name and a count (`.monospacedDigit()`). **CUSTOM**: macOS has no standard card. Cards are allowed here and in the Big picture clusters only.
- Keyboard and VoiceOver: each card is one element (name, count). Tab reaches each with Full Keyboard Access **[known]**. **Arrow-key movement between cards in a lazy grid is not built in [unverified]**: a CUSTOM gap.

### 8.3 Timeline (Close-up)

- `ScrollView` with `LazyVStack`, not `List`, which adds separators and selection the timeline does not want **[known]**.
- Per entry: a date column aligned to the line, a dot, a title, a count, a row of thumbnails (horizontal `ScrollView`, or the `Layout` protocol to wrap).
- **Dot and line: CUSTOM.** `Circle` plus a line in each row's overlay, drawn full height so segments join. A drawn shape, not a symbol character. Hide both from VoiceOver (`accessibilityHidden`) **[known]**.
- VoiceOver: one container per entry reading date, title, count, then each thumbnail labelled with item number, kind and title **[known APIs]**.
- **What is an entry, and what is its title?** The reference has a titled moment. Annote items have titles but no day or moment does, and v1 has no model to write one. [assumed] one entry per day, titled by its date and count, with no invented title. Open.

### 8.4 Switch between Close-up and Big picture

- The reference has two switches, a top one (Close-up, Big picture) and a bottom one (Timeline, Themes), for what looks like one state. [assumed] **one control**, "Close-up" and "Big picture" [decided names].
- **Native home:** `ToolbarItem(placement: .principal)` holding a segmented `Picker`, where Finder's view switcher sits **[known]**. Reuse-first says use this.
- **Floating pill (reference look): CUSTOM** overlay via `.overlay(alignment: .bottom)` or `.safeAreaInset(edge: .bottom)`. The standard segmented `Picker` draws a recessed rectangular track and cannot be restyled into a black pill **[unverified for macOS 14]**. A custom one needs `accessibilityRepresentation` so VoiceOver still reads one segmented control **[known API]**, plus arrow-key handling. The owner may keep or drop the floating look.
- I could not tell from a still image what the thin black vertical bar beside the top switch is (slider thumb, drag handle or capture artefact).

### 8.5 Search and detail

- `.searchable(text:)`: at the toolbar's trailing edge on macOS 14. ⌘F focusing it **[unverified]**. The sidebar selection is the scope. A second scope control is not needed (issue 8).
- Item detail (note, properties, image, comment preview, Edit note, Open image, Delete, Copy): `.inspector(isPresented:)`, a trailing pane (macOS 14) **[known it exists; look unverified]**, which keeps the timeline wide. The standard alternative is a third `NavigationSplitView` column.
- The comment Copy produces is selectable monospaced text (`.font(.system(.body, design: .monospaced))`) **[known]**.
- Same Copy button and templates as the panel [decided, `00` sec 9].

### 8.6 Big picture: the Themes canvas

A free canvas on a dotted grid. Each cluster has a centred title, a count in monospace and a scatter of small thumbnails.

| Option | What it is | Fit | Cost |
|---|---|---|---|
| Plain grid | `ScrollView` with `LazyVGrid` of cluster blocks | Easiest for keyboard and VoiceOver. All standard. | Loses the scattered look |
| Scrolling canvas with zoom | `ScrollView([.horizontal, .vertical])` with `MagnifyGesture` (macOS 14), or an `NSScrollView` with `allowsMagnification` **[known APIs]** | Closest to the reference. Pinch and scroll are native. | CUSTOM layout. Text scales with zoom. |
| `Canvas` only | Immediate-mode drawing **[known]** | Fast with many thumbnails | Drawn items are not focus or accessibility elements. `accessibilityChildren` may supply a tree, behaviour with `Canvas` **[unverified]**. |

**Recommendation (mine, not a rule):** draw the dotted grid in a `Canvas` as background only. Make clusters real views on top so they can be focused and read. Clusters are laid out by the app. Letting the user drag clusters means saving positions, which is a data-format change needing a version field (`AGENTS.md`). [assumed] not draggable in v1.

**Keyboard and VoiceOver. Nothing on a canvas comes free. All CUSTOM:**
- One accessibility container per cluster, "{theme}, {n} items", with labelled items inside.
- A rotor to jump between themes (`accessibilityRotor`) **[known API]**.
- Tab between clusters, arrows within one, Return opens the detail, Esc closes it (`.focusable()`, `.onKeyPress`, macOS 14 **[known]**).
- Zoom without a trackpad needs on-screen steps or commands. Commands hit the Dock-icon issue (9.3).
- Reduced motion: no animated zoom. Instant or cross-fade.
- **A `List` with a `Section` per theme**, reusing the timeline entry, gives full keyboard and VoiceOver support. Suggested as the accessible route.
- Never show theme membership by colour alone.

Custom gaps: dotted background, cluster layout, cluster block, zoom steps between Close-up and Big picture, keyboard movement.

### 8.7 Theme actions (made by hand, Library only)

| Action | Native choice | Notes |
|---|---|---|
| Add to theme | `.contextMenu` on an item, with a nested `Menu` listing themes and "New theme" **[known]**. Menu items are one line. A check mark on the current theme needs a `Picker` inside the menu **[unverified]**. | Also a `Menu` button in the detail, for people not using right-click |
| Drag a thumbnail onto a cluster | `.draggable` and `.dropDestination` (macOS 13) **[known]** | A second route. Drop feedback is CUSTOM. |
| New theme | A popover with a name field, Create and Cancel. Same pattern as project creation (01 sec 2.5). | "That name is taken." as in 01 |
| Rename | `RenameButton` with `.renameAction` (macOS 13), or double-click the title then an inline `TextField` **[known]**. Return commits, Esc cancels. | Empty name keeps the old one [assumed] |
| Delete theme | Removes the grouping only. Items stay. Reversible, so no dialog: in-place "Deleted" with Undo (01 sec 3.9). Say that items are kept. | |
| Remove one item from a theme | Context menu entry, same Undo pattern | |
| Delete an item | Moves it and its image to the Trash, Undo for 6 seconds (PRD sec 7) | |
| If the owner wants a confirmation | `confirmationDialog` or `alert`: system-drawn, modal to the Library window, in the native theme **[known; sheet or alert form unverified]**. The "no modal" rule is about the island and does not cover the Library, but Undo is quieter. | |

Themes are not in the note card (16-word budget). One theme per item, and where unthemed items show, are open.

### 8.8 Hand off (Copy only)

Bundles a project or one week into the existing per-item Copy comments in one paste. Nothing is sent [decided: Copy only; the bundle reading is assumed].

| Option | Native | Fit |
|---|---|---|
| **Popover** (recommended) | `.popover(isPresented:arrowEdge:)` from the sidebar button, `arrowEdge: .trailing`. Closes on outside click and Esc **[known]**. | Best for a small choice, a live count and one button |
| Sheet | `.sheet`, slides from the title bar and blocks the window **[known]** | Heavier than needed. Only if users pick individual items, which is a new feature. |
| Split button | `Menu(content:label:primaryAction:)` (macOS 13). How it draws: **[unverified]**. | Weak. The count can live only in a menu item's one line. No room for a week stepper. |

Popover contents, all from existing parts:
- A scope choice: this project, or a week. Segmented `Picker`, or two radio rows.
- For a week: the week stepper, "Earlier" and "Later".
- The count as plain text ("{n} items") that updates with the scope. This is the count before copying.
- A Copy button, disabled at zero, reading "Copied" for 2 seconds afterward.
- Do **not** use `ShareLink` or a share sheet. They imply sending.

Size: `AGENTS.md` said worst cases stay under 560 characters per comment. PRD sec 6 says that is now wrong for Frame (a fixed line is added). A bundle has no cap, order or separator defined. Some chat apps may truncate a very long paste **[unverified]**. `ux` decides (issue 6).

---

## 9. Menu bar item, Settings, first run

All three follow the macOS theme.

### 9.1 Menu bar item and menu
- `MenuBarExtra` (macOS 13) in `.menu` style is a real system menu, drawn by the system, not restylable **[known]**. Items: `Button`, `Toggle`, `Picker`, `Divider`, `Section`, submenus. Shortcuts show as glyph text **[known]**. Content is PRD 5.11: Open Library, Settings, Pause or Resume saving, Quit [assumed].
- Conventions **[known]**: an item that opens a window ends with an ellipsis, Settings is ⌘, and Quit is ⌘Q. 01 left the ellipsis off. `ux` decides.
- `SettingsLink` (macOS 14) opens Settings. For an app with no Dock icon, getting Settings to the front is a commonly reported snag **[known it is reported; workaround unverified]**.
- The item must draw an image or text **[known]**. Text with `MenuBarExtra`: **[unverified]**. With `NSStatusItem`, a button title works **[known]**. A template image is tinted by the system **[known]**. `ux` proposes the mark. **Two forms: resumed and paused.**
- On notched Macs, crowded items can sit hidden behind the notch **[known, widely reported]**. Hence the Settings entry in the Library.
- Whether the menu follows the system theme: expected, **[unverified]**.

### 9.2 Settings
- `Settings` scene, ⌘, **[known]**. Fixed width. `Form` with `.formStyle(.grouped)` is the System Settings look (macOS 13). Use `Section`, `LabeledContent`, `Picker`, `Toggle` **[known]**.
- **Panes:** `ux` decides. The Settings `TabView` expects an image per tab **[known]**. If two panes, the options are a segmented switch at the top, standard icon tabs (a native-window icon departure, section 10), or one scrolling `Form`.
- Contents (PRD 5.11): shortcut, hot corner, display style, open at login, permissions status, project name. Figma token only if REST stays (5.4).

| Setting | Native choice | Label |
|---|---|---|
| Hotkey recorder | **CUSTOM**, built in the app. Click, listen for the next combination, show key caps, clear. States in 01 sec 3.13. Global registration is a Carbon `RegisterEventHotKey` call (`HANDOVER.md`), which I recall needs no permission. | known for the call, **[unverified]** for the permission claim |
| Hot corner picker, taken corners disabled and named | Native pieces: `Picker` (`.radioGroup` or `.menu`), `.disabled`. A disabled row that also shows secondary text naming the macOS action has no standard control. **CUSTOM**: a `LabeledContent` row or a radio row with a caption. Per-item disable in a radio group **[unverified]**. Native menu items take no second line **[unverified]**. | |
| Display style (automatic, notch, island) | `Picker` `.segmented` or `.menu`, in `LabeledContent` | known |
| Open at login | `Toggle` with `.toggleStyle(.switch)`. A checkbox draws a check mark and a switch does not. | known |
| Permissions status | `LabeledContent` rows: status text and a button. Automation has no live status (01 sec 3.13). | known |
| Figma token (open, removable) | `SecureField`, Keychain | known |

- Standard window: traffic lights. Minimise and zoom are normally dimmed in a Settings window **[unverified]**.

### 9.3 Library at launch and the Dock
- Opens on launch unless open at login is on [decided]. A window opening at login unprompted would break "never steal focus", hence that rule.
- If the app has no Dock icon, commonly reported: standard key equivalents (copy and paste in fields, ⌘W, ⌘F, ⌘,) may not work without a main menu holding them **[commonly reported; unverified here]**. 01 assumes no Dock icon. A menu bar app opening a window on launch is **[unverified]** (PRD sec 12). Check at the first spike.

### 9.4 First run
- No native onboarding component. Apple's first-run windows are plain windows: a title, a line or two and buttons **[known]**. **CUSTOM** composition: `VStack`, a name `TextField`, the shortcut line, one primary `Button` (`.borderedProminent`).
- Apple often shows the large app icon here **[unverified, from memory]**. No app icon exists yet. A text-only window works.
- Permissions are not asked here [decided]. The prompts are placeholders at first use.

---

## 10. Icons: native windows only

**Departure to report.** `AGENTS.md` and `00` sec 5 ban decorative symbols. PRD sec 9 assumes standard icons in native windows. **The owner has not ruled.** The island stays icon-free except the two marks in decision 6. `ux` decides copy and icon choices. This table gives facts and costs only.

| Place | Convention | Word does the job? | Cost |
|---|---|---|---|
| Sidebar, "All projects" | Apple sidebars put a symbol before each row **[known]** | Yes | Word only: ragged left edge beside project rows with thumbnails. Icon: one symbol to draw and label. |
| Sidebar, project rows | The thumbnail is the mark | n/a | A placeholder for a project with no image |
| Sidebar, New project, Hand off, Settings | A plus for add is conventional **[known]**. Hand off and Settings have no standard mark. | Yes | Words are clearest. A plus is a banned character, though the owner's reference uses one. |
| Sidebar toggle in the toolbar | System chrome **[known]** | No | Removing it is **[unverified]**. Keep it. |
| View switch (Close-up, Big picture) | Finder uses icons, Safari text **[known]** | Yes | Words need nothing extra. Icons repeat the words and need labels and tooltips. |
| Search field | The system draws the magnifier **[known]** | n/a | Hiding it **[unverified]**. Keep it. |
| Toolbar buttons | Icon with tooltip, or `.labelStyle(.titleOnly)` **[known]** | Yes | Title-only toolbar buttons on macOS 14 **[unverified]** |
| Timeline dot and line | A drawn shape, not a symbol | n/a | Structural. State that it is a shape, not the banned dot character. |
| Menu bar item | Needs an image or text **[known]** | Yes with `NSStatusItem` | Text costs width on notched Macs. An image needs a designed mark, none exists. |
| Menu bar menu, context menus | Text, icons optional. Newer macOS adds leading icons to many system menus **[unverified whether it applies to app menus]**. | Yes | None |
| Settings tabs | `TabView` draws an icon per tab **[known]** | Yes | Text-only tab **[unverified]**. One grouped `Form` needs no icons. |
| First-run window | App icon is common **[unverified]** | Yes | No app icon yet |
| Island: project chevron, microphone | Functional marks | Yes: nothing, or "Dictate" | Section 5.1, 5.2 |

Notes for `ui`:
- Icon-only controls need an accessibility label and a tooltip **[known]**.
- SF Symbols cannot be loaded in a standalone HTML file. Draw plain SVG stand-ins labelled approximate, or use words. Licence terms for reproducing the symbols outside an Apple-platform app **[unverified]**.
- The icon fallback of "weight, size, tone and spacing" applies to the island only. Native windows may carry an icon where `ux` and `ui` agree.

---

## 11. What makes a web prototype look like a web page

1. **A page, not surfaces.** No header, hero or centred scrolling column. Draw each surface at roughly real size on a fake desktop with a menu bar strip. Label sizes approximate **[unverified]**.
2. **Type.** System stack, no web fonts. Body is 13 px-equivalent, not 16. Native density is tight.
3. **Cursor.** Arrow on buttons, rows and tabs (`cursor: default`). Only links use the pointing hand **[known]**.
4. **Hover.** Standard macOS buttons have no hover colour **[known as of macOS 14]**. Rows highlight on selection, not hover. No hover underlines. Exceptions: the island's hover state, and menu rows under the pointer.
5. **Focus.** A soft accent-tinted ring on text fields. Buttons show a ring only with full keyboard access **[known; ring size unverified]**. No hard outline.
6. **Selectable chrome.** Labels, buttons and tabs are not selectable (`user-select: none`). Notes, summaries and comment text are.
7. **Borders and cards.** Native buttons are rounded rectangles. Grouped content is inset rows with separators. **Cards are allowed in the All projects grid and the Big picture clusters only (CUSTOM).** Windows get one large soft shadow, no inner shadows.
8. **Flat pure black or white.** Native layers are translucent greys in both themes. Text hierarchy is opacity. The only pure black is the notch fill.
9. **Scrollbars.** Hide the web scrollbar. Draw thin overlay scrollers that fade **[known]**.
10. **Motion.** Animate only state changes (card opens, panel grows), with a spring. No hover transitions or entrance effects. Provide reduced motion.
11. **Corners.** Native corners are continuous (superellipse). CSS radii are circular. Keep radii consistent. No fully round buttons except where a capsule is native.
12. **Text rendering.** `-webkit-font-smoothing: antialiased` gets closer on light-on-dark text **[common practice; effect unverified]**.
13. **Theme.** Flipping the native theme must not touch the island (3.5, item 7).

---

## 12. Typeface and token categories

**Typeface** [known unless noted]
- SF Pro is the system font. CSS: `-apple-system, system-ui`. Monospace: `ui-monospace`. Rounded: `ui-rounded`.
- 13 pt is the standard control and body size. 11 pt is the small control size. The rest of the HIG text-style table **[unverified]**. Check Apple's Typography page before `ui` locks a scale.
- Text styles: `largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2`. Fixed sizes on macOS. Dynamic Type does not apply as of macOS 14.
- Control sizes `.mini, .small, .regular, .large, .extraLarge`. Heights **[unverified]**.
- `.monospacedDigit()` for item numbers, counts and dates so columns do not shift.
- Native labels and buttons use title case. Copy is `ux`'s.

**Token categories, names only.** `ui` defines the values in its first prototype file. I record them when asked. **N** = native, a light set and a dark set. **I** = island, one fixed set. **D** = desktop.

- **Scope and review controls:** scopes native, island, desktop. Controls: native theme, desktop wallpaper, note card light variant (review only).
- **Colour, native (N):**
  - Surfaces: window, content, sidebar, toolbar, control, text field, card, popover, menu (approximation), sheet, alert (approximation).
  - Text: primary, secondary, tertiary, quaternary, placeholder, disabled, link, on-accent.
  - Lines: separator, window edge, card edge, thumbnail edge.
  - States: accent (stands for "the user's accent"), selection key, selection inactive, sidebar selection, focus ring, error, positive status.
  - Key cap (native).
  - Library: timeline line, timeline dot, canvas background, canvas dot, project card edge, cluster title, cluster count, thumbnail placeholder, floating switch (track, selected, unselected, edge).
- **Colour, island (I):**
  - Surfaces: notch fill, island fill, raised surface in the card, note field, button fill, thumbnail edge.
  - Text: primary, secondary, tertiary, placeholder, disabled.
  - Lines: separator, focus ring.
  - Emphasis, error, reminder.
  - Key cap (island), project menu (approximation), capture banner (surface, hint), area-selection overlay (dim, outline, size label), microphone states (idle, listening, disabled).
  - Note card review-only light variant: its own small set, labelled.
- **Colour, desktop (D):** wallpaper light, wallpaper dark, menu bar strip tint (light, dark), system placeholder (prompt, picker, indicator).
- **Type:** the roles above, plus date label, count (monospace), card title, cluster title, key cap label, banner hint.
- **Shape:** radii (window, sidebar inset, control, card, thumbnail, key cap, island, notch bottom corners, floating switch, popover, menu), swappable per macOS look. Thumbnail sizes (sidebar, card, timeline, cluster).
- **Materials**, each with a solid fallback: sidebar, window, popover, menu, sheet. Island solid. Notch solid.
- **Spacing, control heights, elevation** (window, card, floating switch, island).
- **Motion:** state-change spring, view-switch cross-fade, zoom, reduced-motion substitutes.
- **Canvas:** dot spacing, dot size, cluster spacing, zoom steps.

---

## 13. Issues and gaps

**Issues: rule breaks and mismatches**

1. **Icons in native windows** break the symbol ban and are not decided by the owner. Fix: report it. Choose icon or word per place from section 10.
2. **02 section 10 is withdrawn.** Anything built from it would turn every window dark.
3. **A light native window can sit beside the dark island.** Not a rule break. Check it in the prototype (`00` sec 9).
4. **The reference has two switches** for what looks like one state. Fix: one control until the owner says otherwise (8.4).
5. **Empty-card release versus dictation and prompts.** `AGENTS.md`: an empty card hands the keyboard back after about 8 s. While a permission prompt is up or the user is dictating, the card is empty and would release mid-sentence. Fix: the timer pauses during asking and listening. `ux` writes the rule.
6. **Hand off.** (a) No cap, order or separator for a bundle. (b) The Summary's Copy and Hand off both act on a week and copy different things. `ux` names and places them so they are not confused. (c) PRD sec 6: the 560-character worst case no longer holds for Frame.
7. **PRD 5.8 lists a user row** in the Library sidebar. Annote has no accounts. Fix: a Settings entry takes that place, or the row is dropped. `ux` and the owner decide.
8. **Search scope.** 01 puts "All projects" and projects in a scope control beside Search. The reference uses the sidebar. Fix: the sidebar is the scope.
9. **01 predates this scope.** It has a selection line without window snap, and (from the sections I re-read: 3 and the headings) no copy for Hand off, Themes, dictation, the project menu, the attached file name or the redefined Library. `ux` updates it. I have not edited it.
10. **Dictation versus local-first.** Server recognition breaks "no network". Fix: require on-device and disable the mic with a reason (5.2).
11. **Possible clipboard prompt** on the hotkey read (5.4). It could break the "one gesture" promise for Frame saves.
12. **Paths.** PRD sec 7 assumes `~/Annote/`. Fix: `ui` keeps the path as one data string.
13. **The thin black bar in the reference switch** is unexplained (8.4).

**Gaps: missing from the system**

Checked first: both old maps, 01, the references, and the native SwiftUI and AppKit set from memory. No code exists, so there is no system to reuse.

| Thing | Existing options checked | Why short | Reuses |
|---|---|---|---|
| Floating view switch | Segmented `Picker`, toolbar `.principal` | Cannot be styled into a pill | The toolbar `Picker` is the first choice. The pill is optional. |
| Timeline dot and line | `List`, `LazyVStack` | No standard timeline | Item row text, thumbnails |
| Project card | `GroupBox`, plain `Button` | No standard card | `Button`, sidebar thumbnail source |
| Big picture canvas | `LazyVGrid`, `ScrollView`, `Canvas` | No zoomable cluster canvas | Timeline thumbnails, a `List` fallback |
| Selection outline, area overlay | System picker, `screencapture -i` | Fit unverified. No one-gesture window-or-drag. | None |
| Capture banner | Island collapsed state | No standard bar. One mode, so no switch. | Island text styles |
| Dictation states | `TextField`, system Dictation | Button and eight states are new | `TextField`, `Button`, status line |
| Hand off popover | Popover, sheet, split button | Nothing combines scope, count and Copy | Week stepper, Copy button states |
| Theme actions | Context menu, `RenameButton` | The theme model is new | Project-creation pattern, Delete with Undo |
| Key caps, hotkey recorder, week stepper | None standard | | |
| Project thumbnail source, app icon, menu bar mark | None | Undefined or not designed | |

---

## 14. Open questions (best assumption in brackets)

1. **Which macOS version and which language does the owner use?** This decides dictation (5.2), the look (8.1) and the clipboard prompt (5.4). [macOS 14 look. Language unknown, so dictation is shown as possibly unavailable.]
2. **Keep the Figma REST API and token?** [Drop it, as PRD recommends. Keep the notes removable.]
3. **One switch or two** in the Library? [One.]
4. **Where does a project's thumbnail come from, and what is an entry's title?** [Newest item with an image, else a placeholder. One entry per day titled by its date and count.]
5. **Can the owner move clusters by hand? Can an item sit in more than one theme? Where do unthemed items show?** [Not movable. One theme per item. Unthemed items only in Close-up.]
6. **Hand off:** cap, order, separator, and placement next to the Summary's Copy. [The bundle. Nothing capped yet.]
7. **Does choosing a project in the Library make it active?** [No, PRD 5.6.]
8. **Does a menu opened from the note card draw dark or light?** Needs a Mac in light mode. [Dark, with one light review state.]
9. **Microphone and chevron in the island: icon or word?** [`ux` and `ui` decide. An icon needs both to agree.]
10. **Theme delete: Undo or confirmation?** [Undo.]
11. **Does Annote have a Dock icon?** It affects key equivalents (9.3). [None, as in 01.]
12. **Is there a keyboard route to choose a screenshot?** (6) [None until `ux` decides.]
13. **Does the island's note card show a "remove link" control, and what does it say?** [Yes, copy is `ux`'s.]
14. **Native windows: icons, yes or no?** (section 10) [Words by default. Add an icon only where it earns its place.]

---

Nothing was edited or deleted. This is the only file I wrote.
