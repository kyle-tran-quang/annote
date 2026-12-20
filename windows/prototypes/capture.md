# Capture and frontmost prototypes: checklist for the owner

Code: [`capture.rs`](../src-tauri/src/proto/capture.rs) and [`frontmost.rs`](../src-tauri/src/proto/frontmost.rs). Nothing here was run on Windows by the author, so every line below is a thing to check on a real machine.

Run each step from the Proto Lab page or from a terminal: `annote-windows.exe --proto capture <step>` and `annote-windows.exe --proto frontmost <step>`. Use a **release** build for the timings. Run the whole list once on **Windows 10 (22H2, build 19045)** and once on **Windows 11 (build 22000 or later)**, and write PASS or FAIL next to every step.

Privacy: no step prints or saves pixels or text. A report holds sizes, brightness numbers, lengths and a host name. If a report ever shows a window title, a document name or pixel data, that is a FAIL of the whole prototype: stop and tell the author.

## Apps to try

Run steps 2, 3 and 4 with each app in front. Note the result in the last column.

| App | Why | What to put on screen | Result |
|---|---|---|---|
| Notepad | Plain Win32 window | Some typed text | |
| Microsoft Edge | Chromium, GPU drawn | A normal web page | |
| Chrome or Firefox | Other browser engines | A normal web page | |
| File Explorer | Shell window | Any folder | |
| Windows Terminal | GPU text | Some output | |
| Word or Excel | Office, own drawing | A document | |
| A UWP/Store app (Calculator, Settings) | `ApplicationFrameHost` host window | Window open | |
| A video playing in a browser | Hardware video layer | Playing video | |
| A game or full-screen video (borderless) | Exclusive-ish drawing | Running | |
| An elevated (Run as administrator) Notepad | UIPI | Window open | |
| A password manager window or "Hide from screen capture" app | Protected content | Window open | |

## Capture

### 1. support

- **Action:** run `capture support`.
- **Expect:** outcome `manual`. `data.graphics_capture_supported` is `true`. `data.os_build` is the build you are on (19045 on Windows 10 22H2, 22000+ on Windows 11). `data.border_api` names `GraphicsCaptureSession.IsBorderRequired`: "Windows 11" on build 22000+, "Windows 10 2004+" on 19041 to 21999.
- **Expect, assumption to check by eye:** no consent picker or permission prompt appeared at any point (an unpackaged desktop app needs none). If a picker or prompt appeared, the product plan changes: tell the author.
- Windows 10 build 18363 or older, if you have one: `graphics_capture_supported` may be true but `border_api` starts with "none".

PASS / FAIL: ______

### 2. frontmost_window

- **Action:** open Notepad with some text. In Annote click the Proto Lab button for `capture frontmost_window`, then within 5 seconds click Notepad so it is in front. (From a terminal run `annote-windows.exe --proto capture frontmost_window:10`, then click Notepad.)
- **Expect:** outcome `pass`. Detail says "Captured the foreground window with Windows.Graphics.Capture in N ms", the size is close to the Notepad window size (physical pixels), `data.all_black` is `false`, `data.mean_brightness` is above 0, `data.api` is `Windows.Graphics.Capture`, `data.ms` is under 1000 (`data.within_budget` true).
- **Expect, border:** no yellow border flashed around Notepad, and `data.border_hidden` is `true`. On Windows 10 older than 2004 `false` is expected.
- **Expect, fallback:** if `data.api` is `PrintWindow(PW_RENDERFULLCONTENT)`, `data.graphics_capture_error` says why. Record it. A fallback is a PASS only if the result is not black.
- **Expect, no leftovers:** after the step the capture indicator (Windows 11 taskbar or tray "screen capture" dot, if you have one) is gone and Task Manager shows Annote memory does not keep growing when you run the step 10 times.
- Repeat for each app in the table. Minimised and cloaked windows must not be chosen: with Notepad minimised the step must pick another window or say none.

PASS / FAIL: ______

### 3. region

- **Action:** run `capture region` on the primary monitor.
- **Expect:** outcome `pass`. `data.physical_px` is `[400, 300]`, `data.logical_px` is 400x300 divided by `data.scale` (at 150% scale: `[266.67, 200]`), `data.thread_dpi_awareness` and `data.process_dpi_awareness` are both `per-monitor aware`, `data.pixels.all_black` is `false`, `data.rect` is centred on the primary monitor.
- Repeat with Windows display scale at 100%, 150% and 200% (Settings, System, Display). The physical size must stay 400x300 at every scale.
- **Expect, FAIL case:** if awareness says `system aware` or `unaware`, the sizes would be wrong on a second monitor with a different scale. That means the app manifest needs per-monitor v2: tell the author.
- With two monitors of different scale, and the primary one on the right: still 400x300 and not all black.

PASS / FAIL: ______

### 4. selection

- **Action:** run `capture selection:60`.
- **Expect, overlay:** within 1 second a dim, translucent layer covers **every** monitor and stays above all windows, including the taskbar. The cursor is a crosshair.
- **Action:** drag from any point to another, then release.
- **Expect:** a white box follows the drag. On release the overlay disappears at once and the report is outcome `manual` with "Selected WxH px at X,Y (ended by mouse up)". The rect is normalised: drag from bottom-right to top-left gives the same shape with positive width and height. With a monitor to the left of the primary one, X can be negative.
- **Action:** run it again, drag a box across the edge of the screen (to the far side of a second monitor and past it).
- **Expect:** the rect never extends beyond `data.virtual_desktop`.
- **Action:** run it again and press **Return** after starting a drag but before releasing.
- **Expect:** ended by `return`, with the box so far.
- **Action:** run it again and press **Esc** while the overlay shows.
- **Expect:** the overlay closes, report says "Cancelled with Esc", `data.selection` is `null`.
- **Expect, Esc only while selecting:** `data.esc_hotkey_registered` `true`, `data.esc_hotkey_unregistered` `true`, `data.esc_free_after` `true`. Then in Notepad press Esc and in Edge press Esc (close a menu): both still work. Esc must do nothing special when no overlay exists.
- **Alt+Tab test (exact):** run `capture selection:60`, hold Alt and tap Tab, pick another app, release. **Expect:** the overlay is still visible above that app. Press Esc: the overlay closes (global Esc hotkey).
- **Virtual-desktop test (exact):** run `capture selection:60`, press Win+Ctrl+Right to go to another virtual desktop (create one with Win+Ctrl+D first). **Expect and record:** whether the overlay is on the new desktop or stays behind. An overlay that stays behind is acceptable only if Esc still closes it from the other desktop and the report after 60 s says `timed_out` true. Write down what you saw. Then switch back with Win+Ctrl+Left and press Esc.
- **Expect, timeout:** do nothing for 60 s: the overlay closes by itself, detail says "Nothing was done before the time ran out".

PASS / FAIL: ______ (record Alt+Tab: ______ and virtual desktop: ______ separately)

### 5. protected_content

- **Action:** run `capture protected_content`. It makes a white 320x200 window in the middle of the primary monitor for about one second.
- **Expect:** outcome `pass`. `data.affinity_set` and `data.affinity_read_back` are `true`, `data.control.all_black` is `false` (the capture before the flag was set saw the white window), `data.protected.all_black` is `true` or `data.protected_error` is set. Detail says the product shows a plain error.
- **Expect, FAIL case:** `data.protected.all_black` is `false`: protected content came back readable, which the product must treat as a leak. Tell the author.
- Windows 10 older than 2004: outcome `skipped` with "needs Windows 10 2004+" is the correct answer.
- Also check by eye with a real protected window (a DRM video in Edge, or a banking or password-manager window that hides itself from capture): run step 2 with it in front and record whether the result is black or a failure.
- `data.printwindow_readable` is information only: write down true or false.

PASS / FAIL: ______

### 6. encode

- **Action:** run `capture encode` (captures the primary monitor in memory first).
- **Expect:** outcome `pass`. `data.png_bytes` is a plausible size (hundreds of KB to a few MB for a 1920x1080 screen), `data.encode_ms` under 500 in a release build. Nothing is written to disk: check that no new PNG appeared in the Annote data folder or the temp folder (`%TEMP%`).
- On a 4K monitor: record `encode_ms`. Over 500 means the product must encode off the save path.

PASS / FAIL: ______

## Frontmost

Reports print only: the app's name, a window title **length**, a selected text **length** and a web address reduced to its **host**. Check every report against that.

Steps accept a wait in seconds: `foreground:SECONDS`. When Annote is in front the step waits up to that long (default 5, max 60) for another app, then reads 150 ms after it arrives. The Proto Lab window freezes while it waits (the command is not async), so click the app under test straight after pressing the button, or use a terminal.

### 7. foreground

- **Action:** run `frontmost foreground`, then click Notepad within 5 seconds.
- **Expect:** outcome `pass`. Detail names the app ("Notepad"), the exe (`notepad.exe`), a title length in characters and "normal" (not elevated). No title text anywhere in the report.
- **Action:** run it and do not click anything.
- **Expect:** outcome `manual`, "Annote itself is in front".
- **Action:** repeat with an elevated (Run as administrator) Notepad in front.
- **Expect:** outcome `pass`, the detail mentions elevation and says highlighted text and URL will fail for it.
- **Action:** repeat with a Store app (Calculator).
- **Expect:** the app name is Calculator, not `ApplicationFrameHost`.

PASS / FAIL: ______

### 8. selected_text

- **Action:** type "hello world" in Notepad and select it. Run `frontmost selected_text:10`, then click into Notepad quickly. (The selection must still be visible, so click the Notepad title bar and not the text.)
- **Expect:** outcome `pass`, detail "11 UTF-16 units highlighted (text not shown)", `data.selected_len` 11, `data.ms` under 500.
- **Action:** select nothing and run again.
- **Expect:** outcome `manual`, "TextPattern answered with an empty selection", `data.selected_len` 0, not a failure.
- **Action:** repeat in Edge (select a paragraph on a page), Word, and a password field.
- **Expect:** Edge and Word give `selected_len` (Edge may need a second try, the step retries once itself). The password field gives outcome `manual`, `data.password_field` true, and no length at all. An app with no text pattern (some games, Electron apps) gives `manual` with "needs the clipboard fallback": record which apps.
- **Action:** repeat with elevated Notepad in front.
- **Expect:** a clear `fail` or `manual` detail (UI Automation cannot read an elevated app), not a crash or hang.

PASS / FAIL: ______

### 9. browser_url

- **Action:** open a page in Edge, run `frontmost browser_url:10`, click Edge.
- **Expect:** outcome `pass`, only the host (for example `example.com`), no path, no query, no user name. Repeat for Chrome, Firefox, and a private/InPrivate window (the hint says private).
- **Action:** run it with Notepad in front.
- **Expect:** outcome `skipped`, "not a known browser".
- **Action:** type text into the address bar without pressing Enter and run again.
- **Expect:** a host only for something that looks like an address, nothing for plain search text.

PASS / FAIL: ______

### 10. bundle

- **Action:** run `frontmost bundle:10` with Edge in front and some text selected.
- **Expect:** outcome `pass`, one detail line with app, selection outcome and url outcome, `data.total_ms` under 500 (`within_budget` true). The clock starts after the wait for the app switch.
- **Action:** repeat with Notepad in front.
- **Expect:** `pass`, url "not a browser".
- Record `total_ms` for each app in the table above.

PASS / FAIL: ______

## What to send back

The PASS or FAIL line of every step on both Windows versions, the filled-in app table, and the three things that need a person's eye: whether a consent prompt ever appeared, whether the yellow capture border appeared, and what the selection overlay did on a virtual-desktop switch.
