# Annote Windows UI Tests

Headless Chrome test suite for sub-task 7 of the Annote Windows port (`windows-port-plan.md`).

## How to run

Requirements:
- Node v24+
- Google Chrome installed at `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`

Commands:
```bash
cd windows/ui
npm run build
npm run test:ui        # Island and panel UI suite (52 checks)
npm run test:library   # Library window UI suite (70 checks)
```
*(If `dist/` is missing, the runners automatically run `npm run build` first).*

## Architecture

- **`cdp.mjs`**: Minimal Chrome DevTools Protocol (CDP) client over Node's native `WebSocket` and `fetch`. Launches headless Chrome (`--remote-debugging-port`, `--headless=new`, `--user-data-dir=<tmp>`), serves `windows/ui/dist` via a lightweight static HTTP server, and dispatches real mouse/keyboard events (`Input.dispatchMouseEvent`, `Input.dispatchKeyEvent`, `Runtime.evaluate`, `Page.navigate`, `Emulation.setEmulatedMedia`, `Emulation.setDeviceMetricsOverride`).
- **`ui.check.mjs`**: Standalone runner containing 52 named UI checks for the island and panel:
  1. Island views (collapsed, peek, selecting, error with/without fix, confirm, nudge, undo, card, panel)
  2. Word budgets measured from the DOM using `words::count` rules
  3. Banned words and decorative symbols validation against `core/src/words.rs`
  4. Component string literal scanning
  5. Note card keyboard interactions (Return, Ctrl+Return, Esc, Shift+Return, non-activating keyboard mode, Save menu, picture copy, Delete, hint states)
  6. Panel interactions (Return submit, Esc close, tablist/arrow navigation, row click/copy/edit, summary item tokens, week navigation, empty states)
  7. Pill commands (error fix/dismiss, nudge dismiss, undo, notch click)
  8. Accessibility basics (accessible names, ARIA roles, tab order, focus ring styles, >= 4.5:1 text contrast)
  9. `prefers-reduced-motion` compliance
- **`library.check.mjs`**: Standalone runner containing 70 named UI checks for sub-task 8 (Library window page `#library`):
  1. Frame (first-match-wins body resolution for settings, project settings, grid, item, themes, arrange, timeline; sidebar toggle; Back button; search input and Esc clear; mode switches; Ctrl+F shortcut; Esc item exit guard; toolbar notice live region)
  2. Projects (first tile creation; sidebar rows and item count; active project marker words; AddMenu conditional mounting, popup items, keyboard navigation, file chooser base64 conversion; delete confirmation dialog; About blur commit)
  3. Timeline (groups and headings; day heading inline rename; Ctrl-click and Shift-click picks; Ctrl+A select all; Esc clear picks; zoom slider and zoomBy buttons; Home/End zoom keys; Starred filter toggle; empty states)
  4. Item (title/note inline editing; focusNote auto-focus; quieter facts rows; Star, Copy, Delete ops; Move targets dropdown; Left/Right keyboard navigation; UndoBar live region; PictureEditor mounting)
  5. Themes (card geometry positioning; pointer pan; Ctrl+wheel zoomBy; +/- keyboard zoom; card selection; empty state)
  6. Arrange (story and not-placed rows; Alt+ArrowUp/Down keyboard reorder; place unplaced item; section rename; move buttons; aria-live region move announcement; copy outline)
  7. Handoff (scope buttons and disabled state; copy prompt; open folder; add target; target selection and removal)
  8. Editor (style controls reflection; slider draft render and sharp release; Save, Save to Downloads, Revert, Cancel ops; preview rendering; reset to default)
  9. Across all (banned words/symbols/emoji scan; accessible names for interactive controls; vocabulary membership in words.json and user state; keyboard tab focus rings; light/dark text contrast token scaling >= 4.5:1; prefers-reduced-motion; 640x420 window reachability)

## Copy output and length caps

Copy output formatting per item kind (Frame, Build, Text, Image, Note) and the 280-character note / 140-character quote length caps are computed by the Rust core (`core/src/comment.rs`), not in JavaScript.

To test Copy templates, length caps, and determinism against the parity fixtures, run:
```bash
cargo test -p annote-core
```
