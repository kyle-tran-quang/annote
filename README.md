# Annote

Never lose your design decisions and materials.

Annote is a free, open source Mac app that lives in your notch, or as a small pill on Macs without one. Press one key to save what you are looking at, then add a line on why. Your notes roll up into a weekly Summary you can edit into a case study.

Annote is in beta. Things are not perfect, and [your feedback](https://github.com/kyle-tran-quang/annote/issues) helps.

![The Annote note card](assets/note-card.png)

## Download

Get the latest version from the [Releases page](https://github.com/kyle-tran-quang/annote/releases/latest). Download the `.dmg`, open it, and drag Annote to Applications.

Requires macOS 14 or later.

### If macOS says it can't verify Annote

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
