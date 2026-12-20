# Island prototype: Windows checklist

Question: can a small topmost pill sit at the top centre of the screen, show without stealing focus, take the keyboard only on demand, hand it back, stay off the taskbar and Alt+Tab, and follow monitors, DPI and display changes?

Code: `windows/src-tauri/src/proto/island.rs`. It makes its own Win32 window (ex-styles `WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST`) on a thread with a message loop. Nothing here was run on Windows by the author. Every result below is yours to record.

Run on **Windows 10** and **Windows 11** (note build number: `winver`). Run each step with `annote-windows.exe --proto island <step>`, or from the Proto Lab page. **All steps must run in the same app process** (the Proto Lab page), because the pill and counters live in the process. The CLI form only works for single steps that need no earlier step.

Setup: open Notepad with some text, click in it so the caret blinks. This is the "someone mid-sentence" window.

Record for each step: PASS or FAIL, plus the `detail` text.

---

1. **create**
   - Action: run step `create`.
   - Expect: report outcome `pass`; `detail` says computed rect equals `GetWindowRect` (at 100% scale 220x36 at x = (screen width - 220) / 2, y = 6). Nothing is visible yet.
   - Result: PASS / FAIL

2. **show_no_focus** (Notepad focused first)
   - Action: click in Notepad, then run `show_no_focus` (use the Lab's button, or `--proto` from a second terminal and click back into Notepad within 2 s).
   - Expect: a black pill appears at top centre, above all windows. The Notepad title bar stays active (not greyed), the caret keeps blinking, and typing still goes to Notepad. Report `pass` with "Foreground unchanged".
   - Result: PASS / FAIL

3. **take_keyboard**
   - Action: click in Notepad again, run `take_keyboard`.
   - Expect: either (a) `pass`: Notepad's title bar greys, the pill is foreground, `ms` is small (under about 100); or (b) `fail` with "Windows refused": the foreground lock. In case (b) the pill stays visible, Notepad stays active, and the pill now accepts a click activation (`WM_MOUSEACTIVATE` returns `MA_ACTIVATE`): click the pill, then check Notepad's title bar greys. Record which of (a) or (b) happened and the `ms`.
   - Also try with the foreground app being a browser, then an elevated (admin) window. Note which refuse.
   - Result: PASS (a) / PASS via click (b) / FAIL

4. **hand_back** (needs 3 to have taken the keyboard)
   - Action: run `hand_back`.
   - Expect: `pass`; Notepad's title bar is active again and typing goes into Notepad. If 3 was refused, the step reports `skipped`; then click the pill, click Notepad, and note whether it returns without a flicker.
   - Result: PASS / FAIL

5. **taskbar_flags**
   - Action: run `taskbar_flags`, then look at the taskbar and press Alt+Tab (hold Alt, tap Tab).
   - Expect: `pass`, `missing` = 0, `appwindow` false; the taskbar has no button for the probe; Alt+Tab (and Win+Tab) do not list it.
   - Result: PASS / FAIL

6. **monitors**
   - Action: run `monitors`. Then plug in a second monitor, ideally a different scale (for example 100% and 150%), and run it again.
   - Expect: one monitor gives `manual` with its rect and `scale`. Two or more give `pass` with one row per monitor. Rects and scale match Settings > System > Display (scale 1.5 = 144 dpi). A monitor left of or above the primary shows negative `left` or `top`.
   - Result: PASS / FAIL / MANUAL (one monitor only)

7. **place_on_cursor_monitor**
   - Action: move the mouse to the second monitor and run it (use the Lab button, or `--proto` from a console then move within the second). Repeat on the primary.
   - Expect: the pill jumps to top centre of the monitor under the cursor and its size looks the same physically on both (220x36 logical, so more pixels at 150%). `computed` equals `actual`. One monitor only: `manual`.
   - Result: PASS / FAIL / MANUAL

8. **fullscreen**
   - Action, test A: play a video borderless fullscreen (YouTube F11 in a browser, or VLC fullscreen), then run `fullscreen`. Test B: start a game in exclusive fullscreen (or `dxdiag`-style D3D fullscreen app) and run it from another route (hotkey or a console on a second screen).
   - Expect: `manual`; `data.name` is recorded for each case (normal is `QUNS_ACCEPTS_NOTIFICATIONS`; fullscreen video usually `QUNS_BUSY`; exclusive D3D `QUNS_RUNNING_D3D_FULL_SCREEN`). Write down whether the pill is visible over the fullscreen content in each case.
   - Result: record state + pill visible yes/no for A and B

9. **display_change**
   - Action: run `display_change` (note counts, probably 0). Then in Settings > System > Display change the scale (100% to 125%) or resolution, then run `display_change` again.
   - Expect: `wm_displaychange` and/or `wm_dpichanged` are above 0 after the change; the pill is still at top centre of its monitor at the new size, not off-screen and not the old pixel size. Also unplug the second monitor while the pill is on it: it should land on the remaining monitor.
   - Result: PASS / FAIL

10. **close**
    - Action: run `close`.
    - Expect: `pass`: pill disappears; Task Manager shows no extra thread-related hang; running `create` again works.
    - Result: PASS / FAIL

---

## Notes to fill in

- Windows 10 build: ______  Windows 11 build: ______
- Foreground lock refused on: ______
- Pill visible over fullscreen video: ______  over exclusive fullscreen: ______
- Anything that flickered or stole focus (any step): ______

Decision hint for sub-task 6: if step 3 passes everywhere, use the on-demand keyboard path; if it is refused in common cases (browser, elevated), ship "click the card to type" (`WM_MOUSEACTIVATE` returning `MA_ACTIVATE`) as the default.
