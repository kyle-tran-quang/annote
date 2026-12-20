# Windows platform prototypes: how to run the Proto Lab

The Proto Lab is a page inside the Windows build of Annote. It lists every prototype step, runs each one on request, and exports what happened as `results.json`. Run it on a real Windows 10 or 11 machine. On a Mac it only shows the page with placeholder rows, and every step reports Skipped.

## Build and run

You need Node 20, Rust stable (MSVC) and the Tauri CLI (`cargo install tauri-cli --version "^2" --locked`). These are the same commands as `.github/workflows/windows.yml`.

Build once and run the built app:

```
cd windows/ui
npm install
npm run build
cd ..
cargo tauri build -- --no-bundle
```

The program is `target\release\annote-windows.exe` at the repository root. Run it. The window is 760 by 900.

Or run in development mode, with two terminals. The config has no start command for the page, so start it yourself first:

```
cd windows/ui
npm install
npm run dev
```

```
cd windows
cargo tauri dev
```

## Open the Lab

The window opens on the normal Annote page. Choose the link "Open the Proto Lab" on that page. The address becomes `#lab` and the Lab shows.

In development mode you can also open `http://localhost:5173/#lab` in a browser to look at the page. Steps will report Skipped there, because the Windows code is not running.

## Run one step from a terminal

`annote-windows.exe --proto <module> <step>` runs one step with the window hidden, prints the report as JSON and writes it to `%TEMP%\annote-proto-<module>-<step>.json` (a release build has no console, so use the file). A step with an argument is written `step:arg`. Steps that keep state from an earlier step (the island pill, the theme probe, the tray icon) must be run from the Lab page instead, because a second process cannot see them.

## Windows warns about the program

Builds are unsigned, so Windows SmartScreen shows "Windows protected your PC" the first time you run the program. Choose "More info", then "Run anyway". This is expected until a code-signing certificate exists.

## What the results mean

| Result | Meaning |
|---|---|
| Pass | The code did what the product needs, and checked it itself. |
| Fail | The call failed or did the wrong thing. The detail says what happened. |
| Manual | The code did its part, and a person has to look. Read the detail, do what it says, then choose Pass or Fail under "What did you see?". |
| Skipped | The step did not run: not Windows, or something it needs is missing. The detail says which. |

Choosing the same Pass or Fail again clears your answer. Running a step again also clears it. Your answers and the last report for each step are saved in the page, under the name `annote-proto-lab`, so closing the window does not lose them.

"Run all non-manual steps" runs steps one at a time, because a step may open a window or hold the clipboard. It skips any step that has already reported Manual. A step that has never run is run once, so on a first pass it can ask you to press a key or move the pointer. Stay at the machine while it runs.

## Run order

1. `island` and `theme` first. Every later check is easier to judge once you know the window and the colours are right.
2. `hotkey`, `double_tap`, `hot_corner`.
3. `capture`, `frontmost`.
4. `clipboard`, `shell`, `dictation`.

The list on the page is the source of truth. A module with no steps yet shows "No steps yet".

## Checklists

Each area has a checklist that says what to look for and what counts as a pass:

- Island: [`island.md`](island.md)
- Theme: [`theme.md`](theme.md)
- Input (hotkey, double tap, hot corner): [`input.md`](input.md)
- Capture and frontmost app: [`capture.md`](capture.md)
- Clipboard, shell and dictation: [`clipboard-shell-dictation.md`](clipboard-shell-dictation.md)

## Return the results

1. Choose "Download results.json", or "Copy results JSON" and paste it into a file called `results.json`.
2. Send `results.json` back with a note of the Windows version and the number of displays.

The file has this shape. Only steps you have run are listed.

```
{
  "generated": "ISO time",
  "userAgent": "the browser string",
  "results": [
    { "module": "island", "step": "...", "outcome": "pass", "observed": null, "detail": "...", "data": {} }
  ]
}
```

`outcome` comes from the code. `observed` is what you chose for a Manual step, or `null`. Nothing else from the page is included.
