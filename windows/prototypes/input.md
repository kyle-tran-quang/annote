# Windows Platform Prototype Verification: Input Subsystem

This document provides a manual verification checklist for the owner on real **Windows 10** and **Windows 11** hardware.
All probes are implemented in `windows/src-tauri/src/proto/{hotkey.rs, double_tap.rs, hot_corner.rs}` and can be executed via the Proto Lab UI or CLI (`annote-windows.exe --proto <module> <step>`).

> **Note**: Cross-compilation and pure logic unit tests pass on macOS, but Win32 runtime interactions must be verified on physical Windows machines.

---

## 1. Global Hotkey (`hotkey`)

### 1.1 Step: `register` (Default Hotkey Registration)
- **Command / Action**: Run `annote-windows.exe --proto hotkey register`.
- **Expected Observation**: Win32 `RegisterHotKey` is called with `MOD_CONTROL | MOD_ALT | MOD_NOREPEAT` and `VK_SPACE` (0x20) on a dedicated message-loop thread. The call succeeds and returns `Outcome::Pass`. If another app holds the shortcut, returns `Outcome::Fail` citing error `1409` (`ERROR_HOTKEY_ALREADY_REGISTERED`).
- **Result**: [ ] PASS / [ ] FAIL

### 1.2 Step: `press` (Global Keypress Delivery & Latency)
- **Command / Action**: Run `annote-windows.exe --proto hotkey press`, then press `Ctrl+Alt+Space` within 10 seconds while another application (e.g. Notepad, Chrome) is in the foreground.
- **Expected Observation**: `WM_HOTKEY` is received by the worker thread message pump. The probe measures elapsed time and returns `Outcome::Manual` with reported latency (< 10 ms). The key event is swallowed and not passed through to the foreground application.
- **Result**: [ ] PASS / [ ] FAIL

### 1.3 Step: `rebind` (Dynamic Unregister & Re-register)
- **Command / Action**: Run `annote-windows.exe --proto hotkey rebind`.
- **Expected Observation**: Default shortcut `Ctrl+Alt+Space` is registered, then unregistered via `UnregisterHotKey`, and rebound to `Ctrl+Shift+F9` using the core `Hotkey` mapping function. The rebind succeeds and returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

### 1.4 Step: `conflict_report` (System-Reserved & Common Shortcut Probe)
- **Command / Action**: Run `annote-windows.exe --proto hotkey conflict_report`.
- **Expected Observation**: Probes `Ctrl+Alt+Del`, `Win+L`, `Ctrl+Shift+Esc`, `Alt+Space`, `Win+Tab`, and `Ctrl+Alt+Space`. OS-reserved shortcuts (`Win+L`, `Ctrl+Alt+Del`, `Ctrl+Shift+Esc`) are rejected by the kernel. App-held shortcuts report conflict status. Returns `Outcome::Pass` with summary JSON.
- **Result**: [ ] PASS / [ ] FAIL

### 1.5 Step: `elevation` (UIPI / Elevated Window Foreground Test)
- **Command / Action**: Open an elevated window (e.g., Task Manager or Administrator Command Prompt) and focus it. Run `annote-windows.exe --proto hotkey elevation` and press `Ctrl+Alt+Space`.
- **Expected Observation**: `RegisterHotKey` delivers hotkey events globally regardless of foreground window integrity level (UIPI does not block hotkey delivery to lower-integrity windows). Returns `Outcome::Manual`.
- **Result**: [ ] PASS / [ ] FAIL

### 1.6 Step: `clean_exit` (Unregistration Hygiene)
- **Command / Action**: Run `annote-windows.exe --proto hotkey clean_exit`.
- **Expected Observation**: Registers a hotkey, unregisters it, and immediately re-registers on another thread. Confirms no registration leaks or orphan IDs remain in the session table. Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

---

## 2. Modifier Double-Tap (`double_tap`)

### 2.1 Step: `watch_ctrl` (Double-Tap Detection via Polling)
- **Command / Action**: Run `annote-windows.exe --proto double_tap watch_ctrl`, then tap `Ctrl` twice within 0.4 seconds (with tap hold duration < 0.35s).
- **Expected Observation**: Background worker polling `GetAsyncKeyState` at 50 ms feeds `DoubleTapDetector`. Double-tap fires cleanly upon release of the second tap. Returns `Outcome::Manual` with timestamp.
- **Result**: [ ] PASS / [ ] FAIL

### 2.2 Step: `cancel_key` (Interleaved Key Cancellation Rule)
- **Command / Action**: Run `annote-windows.exe --proto double_tap cancel_key`. Perform the following sequence:
  1. Hold `Ctrl` down.
  2. Press `C` (or click mouse).
  3. Release `Ctrl`.
  4. Tap `Ctrl` again within 0.4s.
- **Expected Observation**: The intermediate key press/click increments the activity counter, placing `DoubleTapDetector` into `Phase::Spoiled`. No double-tap trigger occurs. Returns `Outcome::Manual`.
- **Result**: [ ] PASS / [ ] FAIL

### 2.3 Step: `timer_jitter` (50 ms Polling Jitter & CPU Cost)
- **Command / Action**: Run `annote-windows.exe --proto double_tap timer_jitter`.
- **Expected Observation**: Samples 100 iterations (~5.0 s). Measures sampling intervals: mean ~50 ms, jitter standard deviation < 5 ms, CPU execution cost < 15 µs per sample (< 0.05% CPU on a single core). Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

### 2.4 Step: `uac_isolation` (Session & Desktop Isolation Probe)
- **Command / Action**: Run `annote-windows.exe --proto double_tap uac_isolation`. Test double-tapping `Ctrl` while:
  1. Another normal window is focused.
  2. An elevated Administrator window is focused.
  3. A UAC consent dialog or Lock Screen is active.
- **Expected Observation**: Normal and elevated windows allow `GetAsyncKeyState` physical state reading. Secure desktop switches input queues, isolating physical keystrokes until returning to the user desktop. Returns `Outcome::Manual`.
- **Result**: [ ] PASS / [ ] FAIL

### 2.5 Step: `win_key_behavior` (Windows Key Start Menu Interception)
- **Command / Action**: Run `annote-windows.exe --proto double_tap win_key_behavior`. Tap the standalone `Windows` key.
- **Expected Observation**: Releasing the standalone `Win` key prompts the Windows Start Menu. The report recommends `Ctrl`, `Alt`, or `Shift` as standard double-tap modifiers on Windows to avoid Start Menu interference. Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

---

## 3. Hot Corner Detection (`hot_corner`)

### 3.1 Step: `scan` (Multi-Monitor Enumeration & Corner Coordinates)
- **Command / Action**: Run `annote-windows.exe --proto hot_corner scan`.
- **Expected Observation**: `EnumDisplayMonitors` and `GetMonitorInfoW` enumerate all connected displays, returning `rcMonitor`, `rcWork`, and exact corner coordinates (TL, TR, BL, BR) in Win32 virtual screen coordinates. All corners are reported free. Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

### 3.2 Step: `dwell` (0.4 s Dwell Confirmation)
- **Command / Action**: Run `annote-windows.exe --proto hot_corner dwell`, then move the pointer into the Top-Left corner of the primary display and hold it still for at least 1.0 s.
- **Expected Observation**: Cursor position clamped to `(left, top)` satisfies the `4.0` px inset tolerance. After resting for 0.4 s (400 ms), the hot corner fires once. Returns `Outcome::Manual` with cursor coordinates and dwell confirmation.
- **Result**: [ ] PASS / [ ] FAIL

### 3.3 Step: `drag_ignored` (Mouse Drag Suppression)
- **Command / Action**: Run `annote-windows.exe --proto hot_corner drag_ignored`. Hold down the Left Mouse Button (e.g. simulating dragging a file/window), move into the Top-Left corner, and release the button inside the corner.
- **Expected Observation**: `GetAsyncKeyState(VK_LBUTTON)` suppresses dwell. Entering with a button held marks the detector `Spent`. Releasing inside does not fire until the cursor leaves and returns without buttons pressed. Returns `Outcome::Manual`.
- **Result**: [ ] PASS / [ ] FAIL

### 3.4 Step: `cooldown` (1.5 s Cooldown Enforcement)
- **Command / Action**: Run `annote-windows.exe --proto hot_corner cooldown`.
- **Expected Observation**: State machine feeds test ticks: initial trigger fires at 400 ms dwell; immediate re-entry during 1.5 s cooldown is ignored; re-entry after 1.5 s cooldown triggers a new dwell cycle. Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

### 3.5 Step: `taskbar` (Taskbar Geometry & Overlap Inspection)
- **Command / Action**: Run `annote-windows.exe --proto hot_corner taskbar`.
- **Expected Observation**: `SHAppBarMessage(ABM_GETTASKBARPOS)` reports taskbar edge (default: Bottom) and bounding rectangle. Identifies that Bottom-Left overlaps Start / Taskbar widgets and Bottom-Right overlaps Show Desktop / notification tray. Recommends Top-Left and Top-Right as unhindered hot corner targets. Returns `Outcome::Pass`.
- **Result**: [ ] PASS / [ ] FAIL

### 3.6 Multi-Monitor & DPI Scaling Manual Checklist
- [ ] **Dual/Triple Monitors**: Move cursor into all 4 corners of secondary displays (including negative virtual coordinate bounds). Verify detection works across all active displays.
- [ ] **Mixed DPI Scaling**: Test primary monitor at 100% and secondary monitor at 150%/200% scaling. Verify pointer clamping and corner detection tolerance function accurately without off-by-one boundary misses.
- [ ] **Fullscreen Application**: Run a fullscreen borderless app/game or video player. Verify `GetCursorPos` polling continues to detect hot corner dwell without losing cursor visibility.
