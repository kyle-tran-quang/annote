# Annote: developing

An app that lives in the notch, or as a floating pill on Macs without one and on Windows. It keeps a decision log for designers, so they can tell honest stories about their work without breaking flow. The Mac app is native SwiftUI. The Windows app is a Tauri 2 shell with a React UI over a shared Rust core.

One gesture saves what you are looking at. A note field opens at once, already focused. Saved items roll up into a weekly Summary and a visual Library.

## Status

**Mac:** Prototype. It builds with SwiftPM and runs as a menu bar app. It shows a Dock icon while the Library window is open, and Settings can turn that off. No Xcode project yet. A person has not driven every behavior on a real display, and `PRD.md` and `HANDOVER.md` list what is unproven.

**Windows:** Sub-tasks 1 to 9 of `windows-port-plan.md` are built, and sub-task 10 (packaging and docs) is done and awaits owner sign-off. That covers the Rust core, the app state machine, the island, note card, panel, Library, picture editor, Settings, first-run, feedback and an update flow. **Nothing has been run on a Windows machine or a Windows CI runner from the sessions that wrote it.** The Rust and UI tests passed on macOS only. `HANDOVER.md` lists what is verified and what is not. The in-app updater on Windows is a stub (see Updates below).

Releases attach files for both platforms. Mac builds are signed ad hoc or with a free Personal Team certificate. The Windows installer is unsigned, so SmartScreen warns on first run (see Windows signing below).

## How it works

- **Save.** Press `Control+Option+Space` (rebindable). The item is written first, then the note card opens with the note field focused.
- **Note card.** `Return` saves the note. `Command+Return` saves and copies the comment. `Esc` skips the note and keeps the item.
- **Island.** Click the notch or pill to open the panel with the Timeline and Summary.
- **Hot corner.** Off by default. Only corners macOS leaves free can be chosen.
- **Library.** A window with projects, a timeline with zoom, Themes, Hand off and Settings.
- **Copy.** The only agent feature. It puts a short comment on the clipboard, built from a template, ready to paste into a coding agent or chat. No model is involved.

An item is one of five kinds: Frame, Text, Build, Image or Note.

## Requirements

**Mac:**
- macOS 14 or later
- Swift 6 toolchain (Xcode or Command Line Tools)
- Rust stable toolchain (`rustup`, targets `aarch64-apple-darwin` and `x86_64-apple-darwin`) for building the shared `core/` static library (`scripts/build-core.sh`, called automatically by `scripts/bundle.sh` and `scripts/check.sh`)

**Windows:**
- Windows 10 or later
- Rust stable toolchain (`rustup`, target `x86_64-pc-windows-msvc`) and the Visual Studio C++ build tools
- Node 20 or later and npm (for the React UI)
- WebView2 runtime. Windows 11 and Windows 10 from April 2018 have it. The Tauri installer downloads it when it is missing (Tauri's default `downloadBootstrapper`, per https://v2.tauri.app/distribute/windows-installer/). **Unverified:** that this project's installer does so, because the config has not been built into an installer here.
- Tauri CLI: `cargo install tauri-cli --version "^2" --locked`

## Build and run

### Mac

```
scripts/bundle.sh
open build/Annote.app
```

`scripts/bundle.sh` writes `build/Annote.app` from a fast build: a debug build with `-O`, in its own folder, `.build-fast`. Changing one file takes about 3 s of compiling where a release build takes about 16 s (measured 2026-12-17; a clean build is about 16 s against 28 s). The editor's drawing runs at release speed and the app is stamped for the same macOS 27.2 SDK, so it looks the same. It also carries the `--render-previews` developer flag, so it is for trying a change and is never shipped. `RELEASE=1 scripts/bundle.sh` makes the real release build, and `scripts/package.sh` always does. The script refuses a release binary that contains the developer flag.

It signs with the one Apple Development identity in your keychain, and ad hoc when there is none. To pick one yourself, or to force ad hoc with `-`:

```
SIGN_IDENTITY="Apple Development: ..." scripts/bundle.sh
```

Find your identity with `security find-identity -v -p codesigning`.

Why this matters: an ad hoc signature is the hash of one build, so every rebuild is a different app to macOS and its Screen Recording entry goes stale. With a certificate the identity is the bundle id plus the certificate, which stays put (checked 2026-12-12: two different builds print the same `designated =>` line). `scripts/package.sh` signs ad hoc unless you set `SIGN_IDENTITY`, because a certificate's subject (email, user id, name) is readable by anyone who downloads the app.

### Windows

Run these on Windows, from the repo root unless a folder is named. They are the commands the CI workflows use. The UI has to be built before `cargo tauri build`.

```
npm install --prefix windows/ui
npm run build --prefix windows/ui
cd windows
cargo tauri dev                  # runs the app with the dev UI
cargo tauri build --no-bundle    # compiles only
cargo tauri build                # also writes the NSIS installer
```

Test:

```
cargo test --workspace           # the core and the Windows backend
npm test --prefix windows/ui     # test:ui, test:library and test:settings
```

`npm test` drives the pages in headless Chrome over the DevTools Protocol, so Chrome must be installed. The Rust and UI tests also run on macOS. Code behind `#[cfg(windows)]` only compiles and runs on Windows. `windows/prototypes/README.md` has the checklists for the behaviors that need a person at a Windows machine.

`.github/workflows/windows.yml` runs the core tests and builds the installer on every push (see the file for the exact branches and paths). The installer is kept as a workflow artifact and is not a release.

## Install

**Mac.** Download `Annote-<version>.dmg` from [Releases](https://github.com/kyle-tran-quang/annote/releases), open it and drag Annote to Applications. The app is not notarized, because that needs a paid Apple Developer membership. The first time, right-click Annote, choose Open, then Open again. If macOS still refuses, go to System Settings, Privacy and Security, and choose Open Anyway.

**Windows.** Download `Annote-<version>-windows-x64-setup.exe` from the same page and run it. It is an NSIS installer, per user, so it needs no administrator rights. SmartScreen shows "Windows protected your PC": click More info, then Run anyway (see Windows signing). The installer uses Tauri's default WebView2 mode, `downloadBootstrapper`, which downloads WebView2 only when it is missing ([Tauri docs](https://v2.tauri.app/distribute/windows-installer/)). **Unverified:** that this installer does that on a Windows 10 machine without WebView2.

## Updates

**Windows (built 2026-12-20, never run on Windows):** Settings, About, Check for updates asks GitHub for the newest release, only when pressed. Update downloads `Annote-<version>-windows-x64-setup.exe` from GitHub (curl.exe from System32, redirects checked by hand against the same host list as the Mac, size and SHA-256 checked against the digest GitHub lists). Restart runs that installer with `/P /UPDATE /R` and the app exits so the installer can replace it and start it again. A copy not in `%LOCALAPPDATA%\Annote` (a build folder, Downloads) shows Download instead. The state machine is `windows/src-tauri/src/app/library/settings.rs`, the real network calls are `windows/src-tauri/src/win/net.rs`, and the pure rules are `core/src/update.rs` (`PackageKind`, `result_for`, `windows_replaceable_place`) and `core/src/sha256.rs`. The release workflow must upload the installer under that exact name. The Mac zip name `Annote-<version>.zip` is untouched.

**Mac:**

Settings, About, Check for updates. It asks GitHub for the newest release, only when you press it. If there is one, Update downloads the release zip, checks its SHA-256 against the digest GitHub lists, checks the app inside, and Restart swaps it in (`UpdateInstall.swift`, PRD 5.25). A copy that cannot replace itself (run from the dmg, or in a folder it cannot write to) shows Download instead, which opens the release page: open the new dmg and drag Annote over the old copy. The release script must upload the zip as `Annote-<version>.zip`: the app looks for that name, and for a digest GitHub adds on upload. Without them the app falls back to Download.

## Package and release

### Mac

```
echo 1.3.1 > VERSION          # the only place the version lives
scripts/package.sh            # dist/Annote-1.3.1.dmg, .zip and .sha256
git add -A && git commit -m "Annote 1.3.1"
scripts/release.sh "One line on what changed"    # pushes, then makes the GitHub release
```

**Version rule** (owner, 2026-12-17). Every release is the last one with its third number plus one: after 1.3.0 comes 1.3.1, then 1.3.2, and from 1.2.x it would be 1.2.(x+1). Always three numbers. The first and second numbers change only when the owner says so. `scripts/check-version.sh` enforces it against the newest `v` tag, and both `package.sh` and `release.sh` run it. For a bigger jump the owner asked for, run `ALLOW_BIGGER_BUMP=1 scripts/package.sh` and the same for `release.sh`. Before 1.3.0 the second number was bumped for features (1.1.0, 1.2.0, 1.3.0). That is no longer the rule.

`release.sh` needs the GitHub CLI signed in to github.com. The tag is `v` plus the version, and the update check compares it with the version inside the app. The app compares the numbers as numbers, so 1.3.10 is newer than 1.3.9.

Ad hoc builds get a new code identity on every rebuild, so macOS may ask for Screen Recording again, and the old entry says off. In the app, the "Reset and allow" button (Settings, Screen Recording, or the island error) clears the app's own entry and asks again. **Unverified:** that a certificate-signed build keeps a real grant across a real rebuild. The identity is the same (measured), but no grant was made and kept.

### Windows

One tag makes both platforms. The version rule above applies to both, and the repo-root `VERSION` file is the only place the version lives. CI passes it to Tauri, so `windows/src-tauri/tauri.conf.json` is not edited by hand for a release.

1. Run the Mac steps above. `scripts/release.sh` makes the GitHub release with the tag `v<VERSION>` and uploads the Mac files.
2. When the release is published, `.github/workflows/windows-release.yml` builds the NSIS installer on a Windows runner and attaches two files to that same release: `Annote-<version>-windows-x64-setup.exe` and `Annote-<version>-windows-x64.sha256`. The checksum file holds the lowercase hex SHA-256, two spaces, then the installer's file name.
3. To run the workflow again for an existing release, start it by hand (`workflow_dispatch`) and give it the tag, for example `v1.3.1`.

The Windows installer is not named `Annote-<version>.zip` on purpose. The Mac updater looks for that exact name, and a Windows file with it would be picked as a Mac update.

The Mac files are still built by hand with `scripts/package.sh` and `scripts/release.sh`. Only the Windows files are built by the workflow. **Unverified:** both Windows workflows and the installer. None has run on a Windows runner from this Mac session. The first real run is the test, so check the release page after it.

## Windows signing

There is no Windows code-signing certificate. Unsigned builds and installers trigger a SmartScreen warning on first run: "Windows protected your PC". The user clicks "More info" then "Run anyway" to proceed. This applies to the release installer and to the workflow artifact.

Self-signed certificates do not remove the warning. The path to suppressing SmartScreen is an EV (Extended Validation) certificate from a trusted CA, which requires paid identity verification. This is out of scope for now.

The README says this plainly in its Windows section, and release notes should say it too. Do not promise a one-click Windows install. The `.sha256` file lets a person check the download (`Get-FileHash` in PowerShell), but it does not remove the warning.

## Checks

```
scripts/check.sh
```

This builds and runs `AnnoteChecks`, a plain executable. It is not an XCTest target, because XCTest needs the Xcode license on the dev machine. It exits non-zero if the build or any check fails.

To see the UI without taking screenshots:

```
swift run AnnoteChecks --shots <folder>       # Library and Settings to PNG
swift run Annote --render-previews <folder>   # island states to PNG
```

## Layout

```
Sources/AnnoteCore/     pure logic: items, vault, Copy templates, hot corner rules
Sources/AnnoteApp/      the app: island, Library, capture, input, settings, voice
Sources/Annote/         app entry point
Sources/AnnoteChecks/   checks and screenshot tools
scripts/                bundle.sh, check.sh, try.sh
designs/                decisions, UX direction, native component maps
wireframes/             clickable wireframe (open index.html)
core/                   Rust crate: shared logic, no OS or UI code
core/fixtures/          golden inputs and outputs for parity tests (sub-task 2)
windows/                Tauri app
windows/src-tauri/      Rust: window control, hotkeys, capture, tray, clipboard, updater
windows/ui/             React UI
```

## Where your data lives

Plain files in `~/Annote/`. The in-memory index can be rebuilt from disk.

```
~/Annote/
  vault.json            next item number
  <project>/
    project.json
    items/              one Markdown file per item
    images/
```

To try the app without touching your real log, run `scripts/try.sh`. It builds a second app, Annote Trial (`scripts/bundle.sh trial`, bundle id `com.annote.trial`), that keeps its log in `/tmp/annote-trial` and its settings in its own domain. It has its own Screen Recording grant, so `scripts/try.sh --reset-permission` never removes the normal app's. A flag cannot do this: macOS starts an app again with no arguments after a Screen Recording grant, which opened the normal app. `Annote --vault <folder>` still works for one launch, and it now keeps the same settings on every launch.

## Privacy

Local-first. Screenshots are sensitive, so the app never logs their content and never polls the clipboard. It reads the clipboard only when you press the hotkey.

## Docs

- `PRD.md`: product requirements. Newer than `AGENTS.md`, and wins on the product where they disagree.
- `AGENTS.md`: product rules and working agreements for agents.
- `HANDOVER.md`: current state and next steps.

## License

MIT. See `LICENSE`.
