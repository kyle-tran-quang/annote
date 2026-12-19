# Annote: developing

A native macOS app that lives in the notch, or as a floating pill on Macs without one. It keeps a decision log for designers, so they can tell honest stories about their work without breaking flow.

One gesture saves what you are looking at. A note field opens at once, already focused. Saved items roll up into a weekly Summary and a visual Library.

## Status

**Mac:** Prototype. It builds with SwiftPM and runs as a menu bar app. It shows a Dock icon while the Library window is open, and Settings can turn that off. No Xcode project yet. A person has not driven every behavior on a real display, and `PRD.md` and `HANDOVER.md` list what is unproven.

**Windows:** Sub-task 1 skeleton only. The Cargo workspace (`core/`) and Tauri skeleton (`windows/`) exist. No product features are built yet. See `windows-port-plan.md` for the full plan.

There are no downloads for either platform. Mac builds are signed ad hoc or with a free Personal Team certificate, so you build it yourself. Windows builds are unsigned; SmartScreen will warn on first run (see Windows signing below).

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

**Windows:**
- Windows 10 or later
- Rust stable toolchain (`rustup`, msvc target `x86_64-pc-windows-msvc`)
- Node 18 or later and npm (for the React UI)
- WebView2 runtime (pre-installed on Windows 10 1803+ and all Windows 11)
- `cargo-tauri` CLI: `cargo install tauri-cli`

## Build and run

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

## Install

Download `Annote-<version>.dmg` from [Releases](https://github.com/kyle-tran-quang/annote/releases), open it and drag Annote to Applications.

The app is not notarized, because that needs a paid Apple Developer membership. The first time, right-click Annote, choose Open, then Open again. If macOS still refuses, go to System Settings, Privacy and Security, and choose Open Anyway.

## Updates

Settings, About, Check for updates. It asks GitHub for the newest release, only when you press it. If there is one, Update downloads the release zip, checks its SHA-256 against the digest GitHub lists, checks the app inside, and Restart swaps it in (`UpdateInstall.swift`, PRD 5.25). A copy that cannot replace itself (run from the dmg, or in a folder it cannot write to) shows Download instead, which opens the release page: open the new dmg and drag Annote over the old copy. The release script must upload the zip as `Annote-<version>.zip`: the app looks for that name, and for a digest GitHub adds on upload. Without them the app falls back to Download.

## Package and release

```
echo 1.3.1 > VERSION          # the only place the version lives
scripts/package.sh            # dist/Annote-1.3.1.dmg, .zip and .sha256
git add -A && git commit -m "Annote 1.3.1"
scripts/release.sh "One line on what changed"    # pushes, then makes the GitHub release
```

**Version rule** (owner, 2026-12-17). Every release is the last one with its third number plus one: after 1.3.0 comes 1.3.1, then 1.3.2, and from 1.2.x it would be 1.2.(x+1). Always three numbers. The first and second numbers change only when the owner says so. `scripts/check-version.sh` enforces it against the newest `v` tag, and both `package.sh` and `release.sh` run it. For a bigger jump the owner asked for, run `ALLOW_BIGGER_BUMP=1 scripts/package.sh` and the same for `release.sh`. Before 1.3.0 the second number was bumped for features (1.1.0, 1.2.0, 1.3.0). That is no longer the rule.

`release.sh` needs the GitHub CLI signed in to github.com. The tag is `v` plus the version, and the update check compares it with the version inside the app. The app compares the numbers as numbers, so 1.3.10 is newer than 1.3.9.

Ad hoc builds get a new code identity on every rebuild, so macOS may ask for Screen Recording again, and the old entry says off. In the app, the "Reset and allow" button (Settings, Screen Recording, or the island error) clears the app's own entry and asks again. **Unverified:** that a certificate-signed build keeps a real grant across a real rebuild. The identity is the same (measured), but no grant was made and kept.

## Windows signing

There is no Windows code-signing certificate. Unsigned builds and installers trigger a SmartScreen warning on first run: "Windows protected your PC". The user clicks "More info" then "Run anyway" to proceed.

Self-signed certificates do not remove the warning. The path to suppressing SmartScreen is an EV (Extended Validation) certificate from a trusted CA, which requires paid identity verification. This is out of scope for now.

Document this in release notes. Do not promise a one-click Windows install.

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
