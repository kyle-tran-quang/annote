# Theme prototype checklist (owner, real Windows 10 and Windows 11)

Run on each machine: `annote-windows.exe --proto theme <step>`, or the Proto Lab page. Each step prints JSON with `outcome` and `detail`. Do the steps in order. Record PASS or FAIL on each line. The probe is a plain 520x340 window titled "Annote theme probe" that the steps open on their own; steps 2, 3, 5, 6 and 7 reuse it.

Machine: ______ Windows version and build (from step 1): ______

1. **OS version.** Run `os_version`.
   Expected: outcome `pass`; `detail` reads "Windows 11 (build N)" with N >= 22000 on Windows 11, or "Windows 10 (build N)" on Windows 10; `data.mica_supported` is true only when N >= 22621.
   Result: PASS / FAIL

2. **Backdrop applied.** Run `backdrop`.
   Expected: outcome `manual`, never `fail`; the probe window appears; `data.applied` is `Mica` on build >= 22621, `Acrylic` on Windows 10 1803 up to build 22620, `Solid` below 17134; `data.hresult` is `0x00000000`.
   Result: PASS / FAIL

3. **Backdrop look.** After step 2, look at the probe.
   Expected: Mica = a soft surface tinted by your wallpaper colour, covering the whole window including the client area, not see-through. Acrylic = a blurred translucent surface; drag another window behind it and its shapes show blurred. Solid = a flat grey. No black rectangle in the client area (black means the backdrop did not take).
   Result: PASS / FAIL

4. **Dark and light, current value.** Run `dark_light`.
   Expected: outcome `manual`; `data.apps` and `data.system` match Settings > Personalization > Colors (Dark = "Dark", Light = "Light"); `data.dark_mode_hresult` is `0x00000000`; the probe title bar is dark when the Apps mode is Dark and light when it is Light; `data.setting_change_events` is a number.
   Result: PASS / FAIL

5. **Dark and light, live change.** Keep the probe open. Note `data.setting_change_events`. In Settings > Personalization > Colors switch "Choose your mode" from Light to Dark (or the reverse). Run `dark_light` again.
   Expected: `data.setting_change_events` is higher than before (at least +1); `data.apps` shows the new mode. The title bar colour follows the new mode only after this second run (the prototype does not re-apply it by itself). Switch the mode back afterwards.
   Result: PASS / FAIL

6. **Accent colour.** Run `accent`.
   Expected: outcome `pass`; `data.accent` is `#RRGGBB` equal to the accent swatch in Settings > Personalization > Colors (compare the hex value shown under "Custom colors" or with a colour picker); `data.source` is `UISettings`. If it says `DwmGetColorizationColor`, note it and the `uisettings_error`; the value should still be a valid `#RRGGBB`.
   Result: PASS / FAIL

7. **Accent follows a change.** Pick a different accent in Settings, run `accent` again.
   Expected: `data.accent` changes to the new colour.
   Result: PASS / FAIL

8. **Font.** Run `font`.
   Expected: outcome `pass`. On Windows 11 `data.variable_installed` is true and `data.family` is `Segoe UI Variable`. On Windows 10 it is normally false with `data.family` `Segoe UI` (if true, Segoe UI Variable was installed separately; fine). `data.segoe_ui_installed` is true on both.
   Result: PASS / FAIL

9. **Corners.** Run `corners`.
   Expected: outcome `manual`, never `fail`. Windows 11: `data.strategy` is `DWMWCP_ROUND`, `data.hresult` is `0x00000000`, the probe has rounded corners (about 8 px). Windows 10: `data.strategy` is `SetWindowRgn`, the probe has rounded corners (about 8 px radius); do not resize the probe before looking.
   Result: PASS / FAIL

10. **Close.** Run `close`.
    Expected: outcome `pass`, detail "Probe window destroyed and its thread stopped."; the probe disappears. Run `close` again: outcome `skipped`, "No probe window is open." Run `backdrop` once more: a new probe opens (the thread and window class can be created again).
    Result: PASS / FAIL

11. **Closing by hand.** Run `backdrop`, close the probe with its X button, run `corners`.
    Expected: no error or crash; a fresh probe opens for `corners`.
    Result: PASS / FAIL

Repeat the whole list on the other Windows version. Decisions the results feed: which backdrop the island and settings use per build (Mica on build >= 22621, Acrylic on Windows 10 1803+ and Windows 11 before 22H2, solid below), whether `DWMWCP_ROUND` or a region is needed, and whether the app can use Segoe UI Variable with a Segoe UI fallback.
