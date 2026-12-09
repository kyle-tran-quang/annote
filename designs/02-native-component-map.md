# Annote: design system audit and native component map

Written 2026-12-08 by the design-systems agent, for the `ui` agent. Design only. No Swift exists.

Labels used throughout:
- **[known]** general platform knowledge I am confident about.
- **[unverified]** from memory, or depends on the OS version or a real device. Check on a real Mac before treating it as fact.
- **CUSTOM** no standard native equivalent. `ui` has to define it.

I had no Mac to test on and made no network calls. Every platform fact below is from memory of Apple's frameworks and Human Interface Guidelines (HIG). Nothing here is a measured value. Where a number would be a guess, I give none.

---

## 1. Audit: does a design system exist?

**No. There is no design system in this project.**

What I searched in `/Users/kyletran/Documents/annote`:
- Every file on disk (glob `**/*`). There are 11: `AGENTS.md`, `HANDOVER.md`, `LICENSE`, `designs/00-decisions-and-patterns.md`, `wireframes/index.html`, `wireframes/app.js`, and four agent files in `.claude/agents/` (chief-of-staff, design-systems, ui, ux).
- `designs/` holds only `00-decisions-and-patterns.md`. No `01` file and no HTML designs exist yet.
- Glob for `*.json, *.css, *.scss, *.fig, *.sketch, *.swift, *.yml, *.yaml, *.mdx, *.stories.*`: no files. No token files, no Swift, no Storybook, no Figma or Sketch files.
- Grep (case-insensitive) for `figma.com`, CSS custom property declarations, "design token", "design system", "Storybook", "style guide", "Tailwind", "tokens.json". The only hits:
  - `wireframes/index.html:8`: one `:root` block with five variables (`--ink --mid --line --bg --paper`).
  - `wireframes/app.js:8`: `figma.com/design/EXAMPLE/Onboarding`. This is fake sample data, not a design file.
  - The four `.claude/agents/*.md` files. They mention the words but define nothing.
- I did not query Figma. The project contains no real Figma link.

What the wireframe CSS is (`wireframes/index.html`, lines 8 to 80): a sketch. Five colour variables, and everything else hard-coded (island `#1c1c1c`, key cap `#2c2c2c`, radii 6, 14 and 16 px). It is light, drawn with a hand-written font stack ("Marker Felt", "Chalkboard SE") and dashed borders. It is not a source for tokens or components. Take the structure and copy from it. Take none of the look.

What does exist is rules, not a system. These bind the visuals and `ui` must keep them:

| Rule | Source |
|---|---|
| No decorative symbols or icons. Banned: ✓ ✕ ● ○ ＋ ▾, emoji. Use words and real buttons. Hierarchy comes from type, weight, spacing, tone and motion. | `designs/00-decisions-and-patterns.md` section 5 |
| Key hints use the key's own name, in a key cap. | `AGENTS.md` Language |
| Dark only, including every window. No light variant and no review toggle for one. | `00` section 9 |
| "Be as close to SwiftUI as possible", read as a style constraint. One direction. Not confirmed as "one", so ask if unsure. | `00` section 9 |
| The island never steals focus. No modal from a reminder. It is non-activating. | `AGENTS.md` Non-negotiables |
| Word budgets per state. Panel title, tabs and footer total 24 words or fewer. | `AGENTS.md` Language, `00` section 5 |
| Inbox tab and count badge exist only when the Inbox has items. | `00` section 4, pattern 6 |
| No third-party runtime dependencies without discussion. | `AGENTS.md` Non-negotiables |

**Verdict:** nothing to reuse. For these prototypes, "the system" is the platform's native one, mapped below. The `ui` agent defines the CSS custom properties (section 12).

---

## 2. Read first: three things that change the look

1. **Which macOS look is being copied?** The app targets macOS 14 and later. Apple announced a redesigned system look ("Liquid Glass") with macOS 26 **[known]**. It redraws standard controls, toolbars and sidebars, and adds a glass material API that needs macOS 26 **[known that it exists; exact API and look unverified]**. This machine reports Darwin 27.2.0 in the environment. Which macOS release that is, I have not verified. Check About This Mac. The owner will see the real app on their own Mac, so "close to SwiftUI" means close to what that OS draws. **Assumption until told otherwise:** copy the look of the owner's installed macOS. Keep radii and materials as swappable tokens so the look can change in one place. Ask the owner which OS they run.
2. **Native controls carry symbols by default.** The owner banned decorative symbols. The list is in section 11. `ui` has to decide, control by control, whether to keep the native symbol, hide it, or replace it with words.
3. **Windows follow system appearance unless the app forces it.** Dark only means the app must force dark. See section 10.

---

## 3. The island (non-activating NSPanel)

**Container**
- `NSPanel` with style mask `.borderless` and `.nonactivatingPanel`, SwiftUI inside an `NSHostingView` **[known]**.
- A borderless window refuses to become key by default. The panel subclass must override `canBecomeKey` so a text field can take typing **[known]**. Whether typing then works without the previous app losing its caret is the M0 spike. **[unverified]**, per `AGENTS.md` Platform notes.
- Window level above the menu bar, all Spaces, and over full-screen apps: the window level and collection-behavior APIs exist **[known]**. The exact level and the full-screen result need a real test **[unverified]**.
- Transparent window so SwiftUI draws the shape: `isOpaque = false`, clear background **[known]**. The system shadow follows the drawn shape, but it may need refreshing when the size changes **[unverified]**.

**Two presentations, same content (`00` section 2)**

| | Notch | Island |
|---|---|---|
| Position | Flush to the screen top, merging with the physical notch | Floating pill with a gap above |
| Fill | **Solid black, not a material.** The physical notch is black, so any translucent or grey fill shows a seam. **[known reasoning]** | Choice for `ui`: solid near-black, so both modes match, or a dark system material. Both are native options. |
| Shape | Square top edge, rounded bottom corners. `UnevenRoundedRectangle` (per-corner radii, macOS 14 and later) **[known]**. Concave "ears" that blend into the notch have no standard shape. **CUSTOM** | `Capsule`, or `RoundedRectangle` with the continuous corner style **[known]** |
| Shadow | None needed (it touches the screen edge) | Soft shadow, because it floats |
| Content area | Cannot draw under the physical notch. Content sits left and right of it in the two top areas the system reports (`auxiliaryTopLeftArea`, `auxiliaryTopRightArea`) **[known]**. Wider states can span below it. | Free layout |

- Notch width and height differ by Mac model. I give no numbers **[unverified]**. Any notch size in the prototype is approximate and must say so (`00` section 6).
- Choose per display from `NSScreen.safeAreaInsets.top > 0`, with a manual override **[known API, per `AGENTS.md`]**.

**States**
- **Collapsed** (4 words): text only. In notch mode it sits beside the physical notch. No standard component for status text at the notch. **CUSTOM**
- **Hover:** SwiftUI `onHover`, or an AppKit tracking area. A tracking area needs the "active always" option, because Annote is not the active app **[known]**. `onHover` inside a non-key panel **[unverified]**.
- **Grow and shrink between states:** SwiftUI animation, with the built-in spring presets `.smooth`, `.snappy`, `.bouncy` (macOS 14 and later) **[known]**. Keeping the panel's window frame in step with the SwiftUI content during animation is a known rough spot **[unverified]**. Reduced motion: the `accessibilityReduceMotion` environment value **[known]**. `00` section 8 asks for a reduced-motion version.
- **Note card, panel, drag over, reminder, errors:** sections 4, 5 and 9.

---

## 4. The note card

| Part | Native choice | Label |
|---|---|---|
| Single-line note field, focused on open | `TextField` with `@FocusState`. Styles `.plain` or `.roundedBorder`. Inside a dark pill, `.plain` on a custom fill is the usual look. | known. Focus inside a non-activating panel is **[unverified]** |
| Return saves | `.onSubmit` on the field | known |
| Esc skips, ⌘Return saves and copies | `.keyboardShortcut(.cancelAction)` and `.keyboardShortcut(.return, modifiers: .command)` on buttons, or `.onExitCommand`. They fire only while the panel is key, which matches the `AGENTS.md` rule that these keys are live only while the island has the keyboard. | known |
| Copy, Undo | `Button` with `.buttonStyle(.bordered)` and `.controlSize(.small)` or `.mini`. `.plain`, `.link` and `.borderless` exist for quiet buttons. `.borderedProminent` draws the accent fill. | known |
| Key caps (Return, Esc, the hotkey) | **CUSTOM.** Menus show shortcuts as plain glyph text, right-aligned. SwiftUI has shortcut types but no view that draws a key cap. | known |
| "Click the note to type" (card without the keyboard) | Same field, drawn in the inactive state. See next bullet. | |

- Standard macOS controls change when their window is not key. Accent fills and selection highlights go grey **[known for standard windows]**. The island is often not key, and the "Click the note to type" state is exactly that. Show the inactive look on purpose. Whether a non-activating panel gets the same treatment **[unverified]**.
- The accent colour comes from the user's System Settings unless the app overrides it **[known]**. See open question 2.
- Copy confirmation: no toast, no check mark. A label change on the button is the native-feeling answer. The words belong to `ux`.

---

## 5. The panel

| Part | Native choice | Label |
|---|---|---|
| Title with project switcher | `Menu` with `.menuStyle(.borderlessButton)`, or `Picker` with `.pickerStyle(.menu)`. Both draw a pop-up with an indicator by default. `.menuIndicator(.hidden)` removes it on `Menu`. Without the indicator the title needs another cue that it is a control. | known. Indicator removal on `Picker` unverified |
| Three tabs | `Picker` with `.pickerStyle(.segmented)` (the macOS segmented control). `TabView` on macOS draws a different, toolbar-like tab bar and is the wrong fit. Inbox is added to and removed from the segment list when it has items. | known |
| Inbox count badge | The `.badge()` modifier works on list rows and tab items. I don't think it applies to a segment **[unverified]**. A count inside the segment label, or beside it, is plain text. A drawn badge is **CUSTOM**. | |
| Note field at top | Same as section 4 | |
| Item list, grouped by day | `List` (backed by `NSTableView` on macOS **[known]**) with `.listStyle(.plain)` or `.inset`, `Section` headers, `.scrollContentBackground(.hidden)` to show the pill's fill, `.listRowSeparator` **[known]**. A `ScrollView` with `LazyVStack` gives more control but loses native selection and keyboard handling. | known |
| Item row (item number, kind, title, note or "No note", Copy) | Composition of `HStack`, `Text` with `.foregroundStyle(.secondary)`, `Button`. Kind is a text word, not an icon. One row component should serve the panel Timeline, the Inbox and the Library window (section 8). | known (composition) |
| Hover-revealed Copy | Via `onHover` state. Not a standard row pattern in macOS apps. Decide whether Copy is always visible. | |
| Summary sections with item-number citations | `ScrollView` and `VStack`. `Text` renders inline markdown only, not headings or lists, so structure is built by hand **[known]**. Citations as tappable links: a `Link` or a custom URL scheme **[unverified]**. Selectable text: `.textSelection(.enabled)` **[known]**. | |
| Summary Copy button | `Button`, as above | known |
| Week stepper | **No native match.** macOS `Stepper` draws vertical up and down arrows for numbers, not previous and next **[known]**. Options: two `Button`s with `.bordered`, or a `ControlGroup` of two buttons. How `ControlGroup` draws outside a toolbar is **[unverified]**. The native previous and next glyphs are chevrons, which fall under the symbol ban (open question 4). Date range text: `.monospacedDigit()` **[known]**. | |
| Scrolling | Native scrollers are overlay and auto-hide by default, and follow the system "show scroll bars" setting **[known]** | |

---

## 6. The macOS menu bar item and menu

- `MenuBarExtra` scene (macOS 13 and later) with two styles: `.menu` (a real system menu) and `.window` (a popover-like window) **[known]**. For "settings and options", `.menu` is the native fit. It is drawn by the system and cannot be restyled **[known]**.
- Menu contents available natively: `Button`, `Toggle`, `Picker`, `Divider`, `Section`, submenus **[known]**. Shortcuts show as glyph text on the right **[known]**.
- Conventions **[known]**: an item that opens a window ends with an ellipsis ("Settings…"), Settings is ⌘, and Quit is ⌘Q.
- `SettingsLink` (macOS 14 and later) opens the Settings window **[known]**. For an app with no Dock icon, getting the Settings window to the front is a commonly reported snag **[known that it is reported; the workaround unverified]**.
- A menu bar item must have something to draw: an image or text **[known]**. A text-only label with `MenuBarExtra` **[unverified]**. With `NSStatusItem` a button title works **[known]**. The mark is an open question (number 5), since icons are banned.
- On notched Macs, crowded status items can end up hidden behind the notch **[known, widely reported]**.
- Whether the menu follows the app's forced dark appearance or the system's **[unverified]**.
- Checkmarks next to toggled items are the native menu default **[known]**. See section 11.

---

## 7. Settings window

- SwiftUI `Settings` scene (opens with ⌘,), titled "Settings" on current macOS **[known]**. Fixed width, not resizable, no zoom **[known convention]**.
- Layout: `Form` with `.formStyle(.grouped)` is the System Settings look (macOS 13 and later) **[known]**. Use `Section`, `LabeledContent`, `Picker`, `Toggle`.
- **Tabs:** the Settings `TabView` expects an image per tab and draws toolbar icons **[known]**. That collides with the icon ban. There are only five settings. **Recommend one scrolling grouped `Form`, no tabs.** This is a recommendation, not a rule.

| Setting | Native choice | Label |
|---|---|---|
| Hotkey recorder | **CUSTOM.** Apple provides no recorder control. A field that, on click, listens for the next key combination, shows it as key caps, and has a clear action. Needs a conflict message (`00` section 3 asks `ux` to place it). Common third-party packages exist, but `AGENTS.md` bars new runtime dependencies without discussion. Global registration uses Carbon `RegisterEventHotKey` (`HANDOVER.md`). | known |
| Hot corner picker, with taken corners disabled and naming the macOS action | Native pieces: `Picker` with `.radioGroup` (macOS only) or `.menu`, and `.disabled`. The macOS Hot Corners sheet uses four pop-ups around a picture of a screen **[unverified from memory]**. A row that is disabled and also shows secondary text naming the macOS action ("Mission Control") has no standard control. **CUSTOM**: a `LabeledContent` row, or a radio row with a caption. Per-item disabling in a radio group **[unverified]**. Native menu items do not take a second line of text **[unverified]**. | |
| Display override (automatic, notch, island, per display) | `Picker` with `.segmented`, or `.menu` per display, inside `LabeledContent` | known |
| Per-project toggles for sources | `Section` per project, `Toggle` per source. A `Toggle` is a checkbox by default on macOS. In a grouped `Form` it is typically drawn as a switch. Set `.toggleStyle(.switch)` explicitly. A checkbox draws a check mark, a switch does not. | known |
| Figma token field | `SecureField` (masks input) **[known]**. Stored in Keychain (`AGENTS.md`). Inline validation has no native component. A caption line in secondary or system red **[known]**. Don't rely on colour alone. | |

- Standard window: traffic-light buttons (close, minimise, zoom). Minimise and zoom are normally dimmed in a Settings window **[unverified]**.

---

## 8. The launch window (library of previous notes)

- `Window("...", id:)` scene (macOS 13 and later) is a single-instance window. `WindowGroup` allows several **[known]**. A library wants one.
- Layout: `NavigationSplitView`, list on the left and detail on the right **[known]**. The sidebar column gets the system sidebar material by default **[known]**. The list uses `.listStyle(.sidebar)`, or `.inset` for a non-sidebar look **[known]**.
- Search: `.searchable(text:)`. In a split view it can sit in the sidebar (`placement: .sidebar`) or in the toolbar **[known]**. The native search field draws a magnifier and a clear button (section 11).
- Toolbar: `.toolbar`, with `.windowToolbarStyle(.unified)` or `.unifiedCompact`. Toolbar items default to icon style. A text-only Copy button in the toolbar **[unverified]**. Copy can sit in the detail area instead.
- Detail area: `ScrollView`, `LabeledContent` rows for properties (file, page, size, link), the note as selectable `Text`, the saved image as `Image` scaled to fit. The comment that Copy will produce is shown as selectable text in a monospaced design, `.font(.system(.body, design: .monospaced))` **[known]**.
- Reuse the same item row and the same Copy button as the panel (`AGENTS.md`, `00` section 9: same templates, no new format).
- Empty library and no search results: `ContentUnavailableView` exists in macOS 14 **[known]**. It draws a large symbol by default. Whether a text-only form is possible **[unverified]**.
- The sidebar toggle button in the toolbar draws a sidebar glyph by default **[known]**. Removing it with `toolbar(removing:)` **[unverified]**.
- This window is the one place with a real title bar and traffic lights. The open question in `00` section 9 stands: whether the library replaces the panel's Timeline or sits beside it.
- **Launch at login:** a window opening unprompted at login would break "never steal focus unprompted" (`AGENTS.md`). The owner said "on launching the app". Open question 7.

---

## 9. First-run window, drag over, reminder, errors

**First-run window**
- No native onboarding component. Apple's own first-run screens are plain windows: a title, one or two lines, a list of rows and buttons **[known]**. **CUSTOM** composition: `VStack`, a title in a text style, a `Form` of `LabeledContent` rows (permission, status, button), a primary `Button`.
- The permission prompts and the privacy panes in System Settings are drawn by macOS. The prototype cannot design them. The app can only trigger them and read the state afterward **[known]**. State to design: not asked, waiting, granted, needs restart. Whether Screen Recording needs an app restart after the grant, and whether macOS re-asks periodically **[unverified]**.
- `AGENTS.md` says permissions are requested at first use with a one-line reason. The brief adds a first-run window. See open question 9.

**Drag over, reminder, errors (all inside the island)**
- **No native component.** Native alerts and confirmation dialogs are modal, and `AGENTS.md` bars a modal from a reminder **[known]**. System notifications are a different surface and need their own permission **[known]**. So these are text and buttons drawn inside the island fill. **CUSTOM**
- Drag over: native drop APIs `.onDrop` and `.dropDestination` with an "is targeted" flag **[known]**. The system's own drop highlight is an accent-colour rounded outline **[known]**. A collapsed non-activating panel receiving a drag from another app **[unverified]**.
- Error and reminder text: system colours adapt to dark **[known]**. Pair colour with words (errors already state problem and fix).
- Announcing changes to VoiceOver from a panel the user did not focus **[unverified]**. Flag it in the prototype notes as untested.

---

## 10. Dark only, forced

- **App-wide:** set `NSApp.appearance = NSAppearance(named: .darkAqua)` at launch. It covers windows and panels the app owns **[known]**. Whether it also reaches menus that a status item opens **[unverified]**.
- **Per window or panel:** `NSWindow.appearance`. Set it on the island panel too **[known]**.
- **SwiftUI:** `.preferredColorScheme(.dark)` on each scene's root view **[known]**. For the panel, which is AppKit hosting SwiftUI, also set the panel's appearance **[unverified that both are needed]**.
- **No Info.plist switch for dark.** `NSRequiresAquaSystemAppearance` forces light, not dark **[known]**.
- **Colours:** use semantic roles so the system supplies the values. Names that exist: `labelColor`, `secondaryLabelColor`, `tertiaryLabelColor`, `quaternaryLabelColor`, `separatorColor`, `windowBackgroundColor`, `controlBackgroundColor`, `textBackgroundColor`, `selectedContentBackgroundColor`, `unemphasizedSelectedContentBackgroundColor`, `placeholderTextColor`, `controlAccentColor` **[known names]**. In SwiftUI: `.primary`, `.secondary`, `.tertiary`, `.quaternary` as hierarchical styles **[known]**. Text hierarchy in dark is made of translucent whites, not fixed greys **[known principle]**. I give no hex or alpha values **[unverified]**. `ui` defines its own tokens and must not claim they equal the system's.
- **Still outside the app's control:** the menu bar itself (tinted by the wallpaper), the system permission prompts, file pickers and system alerts. These may draw light for a user in light mode **[unverified]**.
- **Materials that suit dark.** AppKit `NSVisualEffectView` materials: `.hudWindow`, `.popover`, `.menu`, `.sidebar`, `.headerView`, `.underWindowBackground`, `.windowBackground`, `.sheet`, `.contentBackground` **[known names]**. SwiftUI `Material`: `.ultraThin`, `.thin`, `.regular`, `.thick`, `.ultraThick`, `.bar` **[known]**. Which of them "looks right" over a dark island, I cannot judge from here **[unverified]**. Behind-window blur (showing the wallpaper) needs `NSVisualEffectView` with behind-window blending. A SwiftUI `Material` may blend only within the window **[unverified]**.
  - Notch: solid black, no material (section 3).
  - Library, Settings, first run: the system window background and sidebar material, not custom fills.
- **Prototype tip:** translucent surfaces change with the wallpaper. Show the fake desktop on at least one bright and one dark wallpaper, and check text contrast (WCAG AA) on both.

---

## 11. Where native controls carry a symbol by default

For `ui` to decide with the owner's ban in view. None of these is a recommendation to add an icon.

| Control | Default symbol | Can it be removed or replaced? |
|---|---|---|
| Window traffic lights | Red, yellow and green circles. Glyphs appear on hover of the group **[known]** | They are the window's standard controls. Hiding them via the window's standard buttons is possible in AppKit **[known]**. Keep close at least. |
| Menu items (menu bar menu) | Check mark on a toggled item, arrow on a submenu **[known]** | Not restylable in a system menu. Use items that do not need a check. |
| Pop-up buttons (`Picker` `.menu`, `Menu`) | Up-down or down chevron indicator **[known]** | `.menuIndicator(.hidden)` on `Menu` **[known]** |
| Checkbox toggle | Check mark **[known]** | Use the switch style, which has none |
| Segmented control | None by default **[known]** | n/a |
| Stepper | Up and down arrows **[known]** | Replace with two text buttons (section 5) |
| Disclosure group, outline rows | Triangle chevron **[known]** | Avoid disclosure rows |
| Search field | Magnifier and clear button **[known]** | Hiding the magnifier in SwiftUI **[unverified]** |
| `NavigationSplitView` toolbar | Sidebar toggle glyph **[known]** | `toolbar(removing:)` **[unverified]** |
| Settings `TabView` | Icon above each tab label **[known]** | Avoid tabs (section 7) |
| `ContentUnavailableView` | Large symbol **[known]** | Text-only form **[unverified]** |
| Toolbar buttons | Icon style by default **[known]** | Text label **[unverified]** |
| Menu bar item | Needs an image or text **[known]** | Open question 5 |
| Newer macOS menus | Recent macOS releases added leading icons to many system menus **[unverified whether automatic for app menus]** | Check on the owner's OS |

`TextField` on macOS has no clear button by default **[known]**.

---

## 12. Typeface and sizes, and tokens to record later

**Typeface**
- SF Pro is the system UI font on macOS **[known]**. In CSS: `font-family: -apple-system, system-ui` resolves to it on Apple platforms **[known]**. Monospace: `ui-monospace` gives SF Mono. `ui-rounded` gives SF Pro Rounded **[known]**. Use no web fonts.
- SwiftUI text styles: `largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2` **[known]**. On macOS these are fixed point sizes. Dynamic Type does not apply **[known as of macOS 14]**.
- **13 pt** is the system font size for standard controls and body text. **11 pt** is the small control size **[known]**. The rest of the HIG text-style size table (title, headline, caption and so on) **[unverified]**. Check Apple's HIG Typography page before `ui` locks a scale.
- Control sizes in SwiftUI: `.mini, .small, .regular, .large, .extraLarge` (`.extraLarge` is macOS 14 and later) **[known]**. Their heights **[unverified]**. Do not copy a web button height.
- Weights in use: regular, medium, semibold, bold. Avoid light and thin at small sizes on dark **[known guidance]**.
- Use `.monospacedDigit()` for item numbers (`#112`), counts and week labels so columns do not shift **[known]**.
- Native labels and buttons use title case ("Copy", "Open Library…") **[known HIG convention]**. Lowercase microcopy would stand out. Copy belongs to `ux`.

**Token categories the prototypes will need (names only, nothing defined here)**
1. Type scale (size, weight, line height per role)
2. Colour roles (surface, text hierarchy, separator, accent, selection, focus ring, status or error, key cap)
3. Spacing scale
4. Radii (control, key cap, island, window, notch bottom corners)
5. Materials (notch solid, island fill, window, sidebar, control fill, inactive state)
6. Motion (durations, easing or spring, reduced-motion substitutes)

Two more I expect, outside the six asked for: elevation (shadow) and control heights. Add them only if `ui` agrees.

---

## 13. What makes a web prototype look like a web page, and what to do instead

1. **A page, not surfaces.** No header, hero, centred column or scrolling page. Draw each surface at roughly real size on a fake desktop backdrop: menu bar, island, windows. Sizes are approximate and must be labelled so **[unverified]**.
2. **Web fonts or large type.** Use the system stack. Body is 13 px-equivalent, not 16. Native density is small and tight. Web padding and line height look loose.
3. **Pointer cursor on everything.** In macOS apps buttons, rows and tabs use the arrow cursor. Only links use the pointing hand **[known]**. Use `cursor: default`.
4. **Hover effects.** Standard macOS buttons have no hover state, so no hover colour on buttons **[known as of macOS 14]**. Rows highlight on selection, not hover. No hover underlines.
5. **Web focus outlines.** Use a soft accent-tinted ring around text fields. Buttons show a ring only with full keyboard access **[known behaviour; ring size unverified]**. No hard 2px outline.
6. **Selectable chrome.** Labels, buttons and tabs are not text-selectable (`user-select: none`). Notes, summaries and the comment text are.
7. **Pill buttons, cards and borders.** Native buttons are rounded rectangles. Grouped content is inset rows with separators, not bordered cards with shadows. Windows get one large soft shadow and no inner card shadows.
8. **Flat pure-black and pure-white.** Dark macOS layers translucent greys. Text hierarchy is opacity, not different greys. The only pure black is the notch fill (section 3).
9. **Scrollbars.** Hide the web scrollbar. Use thin overlay scrollers that fade, as macOS draws them with a trackpad **[known]**.
10. **Slow or decorative motion.** Animate only state changes (card opens, panel grows), with a spring. No hover transitions, no entrance effects. Provide reduced motion.
11. **Icon fallback.** With icons banned, do not substitute emoji or Unicode shapes. Use weight, size, tone and spacing.
12. **Corners.** Native corners are continuous (superellipse). CSS `border-radius` is circular. Close enough, but keep radii consistent, and do not use fully round buttons except where a capsule is native.
13. **Text rendering.** macOS draws greyscale-smoothed text. In the browser, `-webkit-font-smoothing: antialiased` gets closer on light-on-dark text **[known common practice; effect unverified here]**.

---

## 14. Open questions (best assumption in brackets)

1. Which macOS version does the owner run, and which look should the prototypes copy? [The owner's installed OS. Keep radii and materials as tokens.]
2. Fixed accent colour, or follow the user's system accent? [Follow the system accent for native controls. Fix any custom colour.]
3. Island fill in island mode: solid near-black or a dark material? [Solid, to match the notch. `ui` shows the alternative if cheap.]
4. Week stepper: are native previous and next chevrons allowed as functional marks, or words only? [Words only, per the ban.]
5. What does the menu bar item show: a word, or a drawn mark? [The word "Annote". Needs a decision.]
6. Settings: one grouped pane, or tabs? [One pane, since tabs expect icons.]
7. Should the Library window open when the app starts at login? [No. Only when the user launches it.]
8. Key caps: show the key's glyph (⌘, ⌃, ⌥) or its written name? `AGENTS.md` says "the key's own name". [Written name for Return and Esc. The glyph for modifiers is `ux` copy to settle.]
9. First-run window vs "request at first use" in `AGENTS.md`. [`ux` decides. Design the window as the brief says.]
10. Hotkey recorder: build it, or adopt a package? [Build it. A package needs the discussion `AGENTS.md` requires.]

Checked and nothing found: no Figma file, no Storybook, no token file, no component code, no earlier HTML designs. Nothing was edited or deleted.
