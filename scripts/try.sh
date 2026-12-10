#!/bin/bash
# Tries the built app without touching your real ~/Annote or your real settings, by running a second app, "Annote Trial".
#
#   scripts/try.sh                       wipe the trial data, build and launch Annote Trial. First run shows again.
#   scripts/try.sh clean                 wipe the trial data and launch nothing.
#   scripts/try.sh --reset-permission    also remove the TRIAL app's Screen Recording grant, so the Allow step shows.
#                                        The normal Annote keeps its own grant: the trial has its own bundle id (com.annote.trial).
#
# Why a second app and not a flag: macOS starts an app again with no arguments after a Screen Recording grant, and that opened the
# normal app. Annote Trial keeps its log in /tmp/annote-trial and its settings in its own domain, so a relaunch lands in the trial.
# Only Annote Trial is quit. Your normal copy is left running. Never touches ~/Annote or the folder chosen in Settings.
# Each run builds a new trial app (about 20 s), and a new build is a new identity to macOS, so its grant may need giving again.
set -euo pipefail
cd "$(dirname "$0")/.."

mode=launch; reset=0
for a in "$@"; do
  case "$a" in
    clean) mode=clean ;;
    --reset-permission) reset=1 ;;
    *) echo "try.sh: unknown argument: $a" >&2; exit 2 ;;
  esac
done

bundle_id=com.annote.trial
dir=/tmp/annote-trial
app=build/AnnoteTrial.app

# Another copy of Annote holds the save shortcut, and a second app cannot register it, so the try step would show "shortcut taken".
# The pattern does not match AnnoteTrial.app. Only the launch mode needs this: wiping is safe with the normal copy running.
if [ "$mode" = launch ] && ps -axo pid,args | grep "[A]nnote.app/Contents/MacOS/Annote" | grep -q .; then
  echo "try.sh: another Annote is running and holds the save shortcut. Quit it from the menu bar icon, then run this again:" >&2
  ps -axo pid,args | grep "[A]nnote.app/Contents/MacOS/Annote" | cut -c1-140 >&2
  exit 1
fi

# Quit the trial first, so it cannot write the folder back while it is wiped. The path names only the trial app.
pattern="AnnoteTrial.app/Contents/MacOS/Annote\$"
if pgrep -f "$pattern" >/dev/null; then
  pkill -f "$pattern" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$pattern" >/dev/null || break; sleep 0.3; done
  pgrep -f "$pattern" >/dev/null && { echo "try.sh: Annote Trial did not quit. Quit it from the menu bar and run this again." >&2; exit 1; }
fi

# The folder is fixed in this script, so there is nothing to refuse. It still must not be a link to somewhere else.
[ ! -L "$dir" ] || { echo "try.sh: $dir is a link. Remove the link and run this again." >&2; exit 1; }
rm -rf -- "$dir"
defaults delete "$bundle_id" 2>/dev/null || true
rm -f -- "$HOME/Library/Preferences/$bundle_id.plist"
# Older runs used flags and named their settings with a number that changed on every launch.
for f in "$HOME"/Library/Preferences/annote.scratch.*.plist; do
  [ -e "$f" ] || continue
  defaults delete "$(basename "$f" .plist)" 2>/dev/null || true
  rm -f -- "$f"
done
echo "Wiped $dir and the trial settings."

if [ "$reset" = 1 ]; then
  tccutil reset ScreenCapture "$bundle_id"
  echo "Removed the trial's Screen Recording grant. Your normal Annote keeps its own."
fi

if [ "$mode" = launch ]; then
  scripts/bundle.sh trial >/dev/null
  [ -d "$app" ] || { echo "try.sh: $app was not built." >&2; exit 1; }
  open -n "$app"
  echo "Started Annote Trial. Its log is $dir."
fi
