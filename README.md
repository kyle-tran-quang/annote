# Annote

Never lose your design decisions and materials.

Annote is a free, open source app that lives in your notch, or as a small pill on Macs without one and on Windows. Press one key to save what you are looking at, then add a line on why. Your notes roll up into a weekly Summary you can edit into a case study.

Annote is in beta. Things are not perfect, and [your feedback](https://github.com/kyle-tran-quang/annote/issues) helps. The Windows version is newer than the Mac one and has had less testing.

![The Annote note card](assets/note-card.png)

## Download

Get the latest version from the [Releases page](https://github.com/kyle-tran-quang/annote/releases/latest).

### Mac

Download the `.dmg`, open it, and drag Annote to Applications.

Requires macOS 14 or later.

#### If macOS says it can't verify Annote

Annote is not signed by Apple yet, because I don't have an Apple Developer account. Signing and notarizing an app costs $99 a year. Until then, macOS may show "Annote can't be opened because Apple cannot check it for malicious software", or "Annote can't be verified", the first time you open it.

The code is open source in this repository, so you can read what it does before you run it. To open it:

1. Drag Annote to your Applications folder.
2. Open Terminal and run:

   ```
   xattr -cr /Applications/Annote.app
   ```

3. Open Annote again.

This removes the quarantine flag macOS puts on files downloaded from the internet. It only affects Annote.

You can also do it without Terminal. Try to open Annote, then open System Settings, go to Privacy & Security, scroll down, and choose Open Anyway.

### Windows

Download `Annote-<version>-windows-x64-setup.exe` from the same Releases page and run it. It installs Annote for your user only, so it does not ask for an administrator password.

Requires Windows 10 or later, 64-bit. Annote uses Microsoft Edge WebView2, which comes with Windows 11 and with Windows 10 from the April 2018 update. If it is missing, the installer is set to download it, so you would need an internet connection for that step. That part has not been tested on a Windows 10 machine without WebView2.

On Windows the default save shortcut is `Ctrl+Alt+Space`, and `Ctrl+Return` replaces `Command+Return`.

#### If Windows says "Windows protected your PC"

Annote is not signed with a Windows certificate, because I don't have one. A certificate that Windows trusts costs money and needs identity checks. Until then, Windows SmartScreen shows "Windows protected your PC" the first time you run the installer.

The code is open source in this repository, so you can read what it does before you run it. To go on:

1. Click More info.
2. Click Run anyway.

This is a warning about who made the file, not a finding that something is wrong with it. Installing takes these two extra clicks.

#### Check the download (optional)

Each release has a file named `Annote-<version>-windows-x64.sha256` with the SHA-256 of the installer. To compare it, open PowerShell in the folder with both files and run:

```
Get-FileHash .\Annote-<version>-windows-x64-setup.exe -Algorithm SHA256
```

The `Hash` it prints should match the text in the `.sha256` file. PowerShell prints it in capital letters and the file uses lowercase, which is the same value.

#### Updating on Windows

In Settings, About, press Check for updates. If there is a newer version, press Update, then Restart. Annote downloads the new installer from GitHub, checks it, and runs it. Nothing downloads until you press Update. If Annote is not installed in its usual folder, or the install fails, the button says Download and opens the release page. You can always run the new installer from the Releases page yourself. This has not been tried on Windows yet.

## How it works

1. **Save.** Press `Control+Option+Space`. Annote saves what is on your screen, or the Figma frame if you copied its link. You can change the shortcut in Settings.
2. **Say why.** A note field opens, already focused. Type a line and press `Return`. Press `Esc` to keep the item without a note.
3. **Look back.** Click the notch or pill to see your Timeline and Summary. Open the Library for projects, themes and search.
4. **Copy.** Every item has a Copy button. It puts a short comment on your clipboard, ready to paste into Claude Code, Cursor, a chat or a Figma comment.

An item is a Frame, Text, Build, Image or Note.

## Permissions

Annote asks when it needs something. The first-run window asks for Screen Recording once, when you press Allow.

- **Screen Recording:** to save a screenshot when you press the hotkey.
- **Microphone and Speech Recognition:** only if you dictate a note. Dictation runs on your Mac.

Because Annote is not signed, macOS may ask for these again after you update it.

## Updating

In Settings, About, press Check for updates. If there is a newer version, press Update, then Restart. Annote downloads the new version from GitHub, checks it, and swaps it in. Nothing downloads until you press Update, and Annote never closes by itself. If Annote is running from the disk image, or from a folder it cannot write to, the button says Download instead and opens the release page. Versions from before this was added have no Update button, so the first one with it is installed by hand.

## Privacy

- Everything is stored as plain files in `~/Annote` on your Mac. You can open, move or delete them.
- There is no account, no cloud and no analytics.
- Annote goes online only when you press a button in Settings. Check for updates sends a plain request to GitHub for the latest release and nothing else. Update, if you press it, downloads that release from GitHub. Send, under Feedback, posts the message you typed, and the email if you gave one, to a form that reaches the developer through Formspree. It sends nothing else.
- Annote reads your clipboard only when you press the hotkey. It never watches it.
- Screenshots and notes are never written to logs.

## Feedback

Found a bug, or something that gets in your way? Use the Feedback card at the bottom of Settings, or the form on the [website](https://kyle-tran-quang.github.io/annote/). Say what you did and what you expected. An email address is optional, and is used only to reply. You can also [open an issue](https://github.com/kyle-tran-quang/annote/issues) if you would like the conversation to be public.

## For developers

See [DEVELOPING.md](DEVELOPING.md) for how to build and test Annote.

## License

MIT. See [LICENSE](LICENSE).
