# Windows Platform Prototype Verification: Clipboard, Shell, Dictation

Checklist for the owner on real **Windows 10** and **Windows 11** machines (run every step on both, and note the build number).
The probes are in `windows/src-tauri/src/proto/{clipboard.rs, shell.rs, dictation.rs}`. Run each from the Proto Lab page or with
`annote-windows.exe --proto <module> <step>`. A step with an argument is written `step:arg`, for example `write_image:dibv5`.

> **Nothing here is verified on Windows.** The pure logic (DIB building and parsing, the format order, registry value parsing, TCP table
> parsing, verdicts) is unit tested on a Mac. Every Win32 and WinRT call was only type-checked. The expected observations below come
> from Microsoft's documentation and the code's own assumptions. If a line disagrees with what you see, the line is wrong, so write down
> what you saw.

Tell Windows 10 and Windows 11 apart by build number: Windows 11 is build 22000 or higher. The dictation `availability` report prints `os_build`.

Do not paste anything private while testing. Clipboard steps put a test picture and the text `Annote clipboard test: ñ é 日本語 ✓` on the clipboard, nothing else.

---

## 1. Clipboard (`clipboard`)

Rules this module follows (AGENTS.md): the clipboard is never polled and no clipboard listener exists (no `AddClipboardFormatListener`, no viewer chain, no timer).
It is read only when `read_image` is run. Check the `data` of the `read_image` report: `listener` must say that none exists.

Decision on history and cloud sync: the Copy comment holds the user's notes, so by default every write sets
`ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory = 0` and `CanUploadToCloudClipboard = 0`.
`no_exclusion` variants exist only so you can see the difference.

### 1.1 Step: `write_text`
- **Command / Action**: Run `clipboard write_text`. Then open Notepad and press `Ctrl+V`.
- **Expected Observation**: Report is PASS, with `read_back_equal: true`, `ms`, `open_attempts`, `owner_window` and `markers_present`. Notepad shows `Annote clipboard test: ñ é 日本語 ✓` with any accented or non-Latin characters intact (the test string has some).
- **Result**: [ ] PASS / [ ] FAIL

### 1.2 Step: `write_text` is hidden from history (Windows 10 and 11)
- **Setup**: Settings > System > Clipboard > Clipboard history: **On**. (Windows 10: also try with Sync across devices on, signed in with a Microsoft account.)
- **Command / Action**: Run `clipboard write_text`. Press `Win+V`.
- **Expected Observation**: The history panel does **not** list `Annote clipboard test: ñ é 日本語 ✓`.
- **Result**: [ ] PASS / [ ] FAIL

### 1.3 Step: `write_text:no_exclusion` (control for 1.2)
- **Command / Action**: Run `clipboard write_text:no_exclusion`. Press `Win+V`.
- **Expected Observation**: The panel **does** list `Annote clipboard test: ñ é 日本語 ✓`. If 1.2 passed and this fails, the history is not working on this PC and 1.2 proved nothing.
- **Result**: [ ] PASS / [ ] FAIL

### 1.4 Step: `write_text` while another program holds the clipboard
- **Command / Action**: Start a clipboard-heavy program (a remote desktop session, or a clipboard manager if you have one) and run `clipboard write_text` five times quickly.
- **Expected Observation**: All five report PASS. An `open_attempts` value above 1 in `data` is fine and means the retry loop (20 tries, 25 ms apart) was needed. FAIL only if a try ends with `OpenClipboard` failing after all retries.
- **Result**: [ ] PASS / [ ] FAIL

### 1.5 Step: `write_image` (all formats at once)
- **Command / Action**: Run `clipboard write_image`. Paste into each target in the table of 1.7.
- **Expected Observation**: Report is PASS and `formats_written` lists the formats put on the clipboard (`read_back_identical: true`): registered `PNG`, `CF_DIBV5` and `CF_DIB`. `Win+V` does not list the picture.
- **Result**: [ ] PASS / [ ] FAIL

### 1.6 Steps: one format at a time
The test picture is 64 x 48: the left half is opaque, the right half is 50% transparent, and an 8 x 8 corner at the top right is fully transparent.
Run each step, paste into **Paint** and **Word**, and write down what you see in the table of 1.7.
- `write_image:png` (the registered `PNG` format only)
- `write_image:dibv5` (`CF_DIBV5`, straight alpha, 124 byte header, `BI_BITFIELDS`)
- `write_image:dibv5_premultiplied` (`CF_DIBV5`, premultiplied alpha, an experiment)
- `write_image:dib` (`CF_DIB`, 24 bit, flattened onto white, no alpha)
- `write_image:no_exclusion` (the full set without the history markers)
- **Expected Observation**: The paste works for at least one single-format step in every target. The corner must be transparent, or white if the target ignores alpha, and never black or a coloured fringe.
- **Result**: [ ] PASS / [ ] FAIL

### 1.7 Paste targets
Fill in with what the paste **produced** after `write_image` (all formats) and after each single-format step. `OK` = picture appears; `alpha` = the transparent corner stays transparent; `BLACK` = transparent areas turn black; `WHITE` = flattened onto white; `NONE` = nothing pasted.
The "Known to prefer" column is from documentation or common practice and is **not verified here**.

| Target | Known to prefer | `png` | `dibv5` | `dibv5_premultiplied` | `dib` | all formats |
|---|---|---|---|---|---|---|
| Paint (classic, Windows 10) | `CF_DIB`; ignores alpha | | | | | |
| Paint (Windows 11) | `PNG` first, then DIBV5; keeps alpha | | | | | |
| Word / PowerPoint | `PNG` or `CF_DIB`; alpha in DIBV5 is often lost | | | | | |
| Slack (desktop) | `PNG` (Chromium reads `image/png`) | | | | | |
| Figma (desktop and web) | `PNG`; falls back to DIB | | | | | |
| Chrome / Edge (a web page text box, Gmail, Docs) | `PNG` | | | | | |
| Firefox | `PNG`, then DIB | | | | | |
| Teams / Outlook | `CF_DIB` or `PNG`; alpha usually flattened | | | | | |
| Notepad | none, text only; must paste nothing | | | | | |

How the alpha handling was chosen (so you know what to compare):
1. `PNG` carries straight alpha and no format ambiguity, so it is listed first and every modern app (Chromium, Figma, Slack) should take it.
2. `CF_DIBV5` is written with straight (non-premultiplied) alpha, a `BI_BITFIELDS` header with masks `R=0x00FF0000 G=0x0000FF00 B=0x000000FF A=0xFF000000`, the sRGB colour space tag and bottom-up rows. This is the classic trap: many readers treat a 32-bit DIB as opaque, or as premultiplied, or look at the alpha mask only if the header is V5.
3. `CF_DIB` is a 24-bit BI_RGB copy flattened onto **white**, because most readers of `CF_DIB` ignore alpha and a black background is worse than a white one.
4. `dibv5_premultiplied` is there to settle which one a target wants. If a target shows a dark fringe with `dibv5` but not with `dibv5_premultiplied`, write that in the notes and tell the lead: the default has to change.
Windows synthesises `CF_DIB` from `CF_DIBV5` and the other way round when only one is present. The all-formats write sets all three so the target never relies on that.

- **Result** (table filled in, nothing pasted as BLACK, nothing missing from all-formats): [ ] PASS / [ ] FAIL

### 1.8 Step: `read_image` (hotkey time read only)
- **Command / Action**: Take a screenshot with `Win+Shift+S` (the picture is now on the clipboard). Run `clipboard read_image`.
- **Expected Observation**: Report is PASS (or MANUAL), `format_used` names the format (order tried: `PNG`, `CF_DIBV5`, `CF_DIB`, `CF_HDROP`), the size in pixels and the time in ms. `data.listener` says that no listener exists and nothing polls.
- **Result**: [ ] PASS / [ ] FAIL

### 1.9 Step: `read_image` from each source
Run `clipboard read_image` after copying a picture from each, and record the format used.
- Paint (select all, copy)
- A browser (right click an image > Copy image)
- Explorer (select a `.png` file, `Ctrl+C`, so only `CF_HDROP` exists)
- Snipping Tool / `Win+Shift+S`
- **Expected Observation**: The picture is read in every case. With a file copied in Explorer the format is `CF_HDROP`. An image with transparency keeps it (check with `read_image:save` and open the PNG it names).
- **Result**: [ ] PASS / [ ] FAIL

### 1.10 Step: `read_image` with no picture on the clipboard
- **Command / Action**: Copy plain text, run `clipboard read_image`.
- **Expected Observation**: Outcome is `skipped` with the message "No picture on the clipboard". No crash, and the clipboard still holds the text afterwards (paste it into Notepad).
- **Result**: [ ] PASS / [ ] FAIL

### 1.11 Step: no polling, no listener
- **Command / Action**: Run `clipboard write_text`, wait 60 seconds, open Task Manager > Details, and read the CPU column for `annote-windows.exe`.
- **Expected Observation**: 0% CPU while idle. Copy a picture in Paint during the wait: nothing happens in the app (no report, no log line). Search the report for a clipboard listener: there is none.
- **Result**: [ ] PASS / [ ] FAIL

### 1.12 Step: `copy_files`
- **Command / Action**: Run `clipboard copy_files`. Paste into an Explorer folder, then into a Slack message box and Teams chat.
- **Expected Observation**: Explorer creates a copy of the PNG. Slack and Teams attach it. The report gives `file_name` (in the temp folder).
- **Result**: [ ] PASS / [ ] FAIL

---

## 2. Tray icon (`shell`)

### 2.1 Step: `tray` and the click events
- **Command / Action**: Run `shell tray`. Find the icon. Left click it once, double click it, right click it and pick **Open Annote**, then **Settings**, then right click and pick **Quit Annote**. Run `shell tray_events`.
- **Expected Observation**: Menu words are exactly `Open Annote`, `Settings`, `Quit Annote` (same as the Mac menu bar). `tray_events` lists one left click (counted on mouse **up**), one double click, and one pick for each of the first two items. Right click opens the menu, left click does not. Picking Quit only reports the pick: the probe does not close the app.
- **Result**: [ ] PASS / [ ] FAIL

### 2.2 Step: where the icon appears (Windows 11 overflow)
- **Command / Action**: On a fresh Windows 11 user (or after `shell tray_remove` then `shell tray`), look at the taskbar tray area and the overflow flyout (the arrow next to the clock).
- **Expected Observation**: A new tray icon is probably **hidden in the overflow**. There is no API to force it visible. The report's `pin_hint_proposal` is the text the product should show: *"Annote is in the tray. If you can't see it, click the arrow next to the clock and drag the Annote icon out."* Settings > Personalization > Taskbar > Other system tray icons lists Annote with a switch. Write down whether the icon landed in the overflow, and the build.
- **Windows 10**: the icon is usually in the overflow too. Record it.
- **Result**: [ ] PASS / [ ] FAIL

### 2.3 Step: tray survives an Explorer restart
- **Command / Action**: With the tray icon showing, restart Explorer (Task Manager > Windows Explorer > Restart).
- **Expected Observation**: The icon comes back without running `tray` again (Tauri re-registers on `TaskbarCreated`).
- **Result**: [ ] PASS / [ ] FAIL

### 2.4 Step: `tray_remove`
- **Command / Action**: Run `shell tray_remove`, then hover over where the icon was.
- **Expected Observation**: The icon is gone at once. Hovering leaves no ghost icon.
- **Result**: [ ] PASS / [ ] FAIL

---

## 3. Taskbar button and staying alive

### 3.1 Step: `taskbar_button` and `taskbar_button_check`
- **Command / Action**: Run `shell taskbar_button`. Wait a second, run `shell taskbar_button_check`, and look at the taskbar.
- **Expected Observation**: A normal window opens and **has a taskbar button**. The check report says the shell expects one (`WS_EX_TOOLWINDOW` clear). Any island window of this app (Agent E) must **not** have a button and must carry `WS_EX_TOOLWINDOW`; the report's `windows` list gives every window of the app with its flags. The same report carries `keep_alive_snippet_for_lib_rs`.
- **Result**: [ ] PASS / [ ] FAIL

### 3.2 Step: `taskbar_button_close`
- **Command / Action**: Run `shell taskbar_button_close`.
- **Expected Observation**: The button disappears. The app is still running (Task Manager > Details). The tray icon, if present, is still there.
- **Result**: [ ] PASS / [ ] FAIL

### 3.3 Staying alive with no window (needs the `lib.rs` snippet)
Tauri exits when the last window closes. That is the lead's file, not this module's. After the lead adds the snippet from the report:
- **Command / Action**: Open the app, close its only window with the X button.
- **Expected Observation**: The process stays in Task Manager > Details, the tray icon stays, and `Quit Annote` from the tray ends the process (it must call `app.exit(0)`, which passes the snippet because its exit code is `Some(0)`).
- **Result**: [ ] PASS / [ ] FAIL

---

## 4. Start with Windows (`shell autostart`)

### 4.1 Step: `autostart` (write, read, delete, restore)
- **Command / Action**: Open `regedit` to `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` before and after. Run `shell autostart`.
- **Expected Observation**: Report is PASS. It wrote value `Annote` as `"<exe path>" --hidden` (path quoted), read it back, parsed it into path and one argument, deleted it and restored what was there before. After the step the registry looks exactly as before.
- **Result**: [ ] PASS / [ ] FAIL

### 4.2 Step: `autostart_on`
- **Command / Action**: Run `shell autostart_on`. Check regedit, then Task Manager > Startup apps (Windows 10) or Settings > Apps > Startup (Windows 11).
- **Expected Observation**: Value `Annote` exists with the quoted path and `--hidden`. Annote is listed as **Enabled** in the Startup apps list.
- **Result**: [ ] PASS / [ ] FAIL

### 4.3 Step: the Startup Apps toggle overrides it
- **Command / Action**: In Startup apps, switch Annote **Off**. Run `shell autostart_read`.
- **Expected Observation**: The `Run` value is still there, but the report's `startup_approved` says **Disabled** (read from `...\Explorer\StartupApproved\Run`, first byte `03`). The product must treat this as "off by the user" and say so in Settings. Note: that byte layout is observed behaviour, not documented by Microsoft.
- **Result**: [ ] PASS / [ ] FAIL

### 4.4 Step: sign out and in
- **Command / Action**: Switch the toggle back **On**, sign out, sign in.
- **Expected Observation**: Annote starts without opening a window (`--hidden`) and the tray icon is there. Do this with the toggle **Off** as well: it must not start.
- **Result**: [ ] PASS / [ ] FAIL

### 4.5 Step: `autostart_off`
- **Command / Action**: Run `shell autostart_off`. Check regedit.
- **Expected Observation**: `Annote` is gone from `Run`. Running it again also reports PASS (deleting a missing value is not an error).
- **Result**: [ ] PASS / [ ] FAIL

---

## 5. One instance (`shell single_instance`)

### 5.1 Step: `single_instance`
- **Command / Action**: Run `shell single_instance` in the first copy. Then start a **second** copy of `annote-windows.exe` and run the same step there.
- **Expected Observation**: The first copy reports that creating the named mutex twice worked (`Local\Annote.SingleInstance.<id>`) and that it now holds the mutex. The second copy reports `second_launch: true` and `first_instance_window_found: true`, and the ping got reply `42`. Run the step in the first copy again: `pings_received_so_far` is 1 (the second copy's ping reached it).
- **Result**: [ ] PASS / [ ] FAIL

### 5.2 Step: `single_instance_release`
- **Command / Action**: Run `shell single_instance_release` in the first copy, then run `single_instance` in a second copy.
- **Expected Observation**: The second copy now becomes the owner. Nothing is left over after the first copy exits.
- **Result**: [ ] PASS / [ ] FAIL

### 5.3 Second user session
- **Command / Action**: With the first copy running, fast-switch to another Windows user and start Annote there.
- **Expected Observation**: It starts normally (the mutex is `Local\`, per session, so another user is not blocked). Write down what happens.
- **Result**: [ ] PASS / [ ] FAIL

---

## 6. Dictation (`dictation`)

The product is **local-first**: audio must not leave the machine. If only the online recogniser works, the product must drop the mic button or ask the owner first.
The report never contains what you said: only its length, the confidence and timings.

### 6.1 Step: `availability`
- **Command / Action**: Run `dictation availability`.
- **Expected Observation**: The report lists: OS build, **Online speech recognition** state (`HasAccepted`: on, off or not set), system speech language, supported topic and grammar languages, whether a recogniser could be created, whether the free-text dictation grammar and the fixed-word list grammar compile, the OneCore and SAPI recogniser tokens, and for every engine whether audio leaves the machine. It ends with one of four `local_first_verdict` values:
  - `NoRecogniser`: no mic button on this PC.
  - `ListOnly`: only fixed word lists work (on-device by documentation), so no free-text notes.
  - `FreeTextOnline`: dictation compiles and Online speech recognition is **on**. Microsoft documents this grammar as a remote web service. Drop the mic button or ask the owner.
  - `FreeTextUnverified`: dictation compiles with Online speech recognition off. Whether it works offline is **not documented**: 6.4 and 6.5 decide.
- **Result**: [ ] PASS / [ ] FAIL (FAIL only if the report is missing or the numbers are plainly wrong; the verdict itself is a finding, record it)

Record per machine: Windows version/build ___, Online speech recognition ___, verdict ___, languages ___.

### 6.2 Step: `permission`
- **Command / Action**: Run `dictation permission` with Settings > Privacy & security > Microphone: **Let desktop apps access your microphone** On. Then switch it Off and run it again.
- **Expected Observation**: On: state `Allowed` or `Unknown` (the app has not recorded yet, so no per-app key exists). Off: `Denied`. No prompt ever appears for a desktop app. Also test with **Microphone access** (the top switch) Off: `Denied`.
- **Result**: [ ] PASS / [ ] FAIL

### 6.3 Step: `open_privacy_settings`
- **Command / Action**: Run `dictation open_privacy_settings`, then `dictation open_privacy_settings:speech`.
- **Expected Observation**: Settings opens on Privacy > Microphone, then Privacy > Speech (where **Online speech recognition** lives). Both calls report MANUAL with `ShellExecuteW` result above 32.
- **Result**: [ ] PASS / [ ] FAIL

### 6.4 Step: `listen`, online speech recognition **off**
Before: Settings > Privacy > Speech > Online speech recognition: **Off**. Microphone access **On**. Turn Wi-Fi off and unplug the cable, so there is no network at all.
- **Command / Action**: Run `dictation listen`, then speak a sentence of about ten words for 5 seconds.
- **Expected Observation (one of)**:
  - Status `Success`, a text length above 0, a confidence, no new network connections: free-text dictation works on the device. **Local-first PASS.**
  - Error `0x80045509` or status `NetworkFailure`: the dictation grammar needs the online setting. **Local-first FAIL for free text.** Product: drop the mic button, or ask the owner to turn it on (which sends audio to Microsoft).
  - `MicrophoneUnavailable` or access denied: fix 6.2 and try again.
- **Result**: [ ] PASS / [ ] FAIL

### 6.5 Step: `listen`, online speech recognition **on**, network up
- **Command / Action**: Turn Online speech recognition **On**, reconnect to the network, run `dictation listen`, speak for 5 seconds.
- **Expected Observation**: Report lists `new_connections`. Any new connection from `SpeechRuntime.exe`, `svchost.exe` or the app to a non-local address while you were speaking is a sign the audio left the PC. Cross-check with Resource Monitor (Network tab, TCP connections) or `netstat -ano` before and after. The report's `limits` field lists what it cannot see (connections shorter than 100 ms, UDP/QUIC). Write down the process names and addresses.
- **Result**: [ ] PASS / [ ] FAIL

### 6.6 Step: `listen:list` (on-device list grammar)
- **Command / Action**: Online speech recognition **Off**, network off. Run `dictation listen:list`. Say one of: *annote, note, copy, save, undo*.
- **Expected Observation**: Status `Success` with text length 4 or 5. No new network connections. This is the only recogniser Microsoft documents as on-device, and it only knows those five words.
- **Result**: [ ] PASS / [ ] FAIL

### 6.7 No text in the report
- **Command / Action**: Read the full JSON of every `listen` report.
- **Expected Observation**: `text_kept` is `false`. The words you said appear nowhere: not in `detail`, `data`, a log file or the console.
- **Result**: [ ] PASS / [ ] FAIL

### 6.8 Missing language
- **Command / Action**: On a PC whose speech language is not installed (or remove one in Settings > Time & language > Language & region), run `dictation availability` and `dictation listen`.
- **Expected Observation**: A clear failure with the `SPERR_NOT_FOUND` hint (`0x8004503A`), not a hang or a crash.
- **Result**: [ ] PASS / [ ] FAIL

---

## 7. Report back

For each machine send the lead: Windows version and build, the filled-in tables 1.7 and 6.1, the result lines above, anything that disagrees with an Expected Observation, and the **local-first answer** from 6.4 to 6.6 in one sentence:
*"On this PC, free-text dictation with Online speech recognition off and no network: works / does not work."*
