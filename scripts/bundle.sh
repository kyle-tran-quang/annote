#!/bin/bash
# Builds a real Annote.app in build/ from the SwiftPM release build.
#
#   scripts/bundle.sh                       sign ad hoc
#   SIGN_IDENTITY="Apple Development: ..." scripts/bundle.sh
#   scripts/bundle.sh trial                 write build/AnnoteTrial.app instead (see below)
#
# TRIAL. `trial` writes a second app, "Annote Trial", with the bundle id com.annote.trial. It keeps its log in /tmp/annote-trial and
# its settings in its own preferences domain, so it can be tried without touching ~/Annote. A launch flag cannot do this: macOS starts
# an app again with no arguments after a Screen Recording grant, which would open the normal app. The trial also has its own Screen
# Recording grant, so resetting it never removes the normal app's. Use scripts/try.sh. Release packaging never uses it.
#
# Why a bundle: a SwiftPM executable has no Info.plist. Without one, macOS ends the process the first time the app asks
# for the microphone or speech recognition, and there is no LSUIElement, so a Dock icon appears. The Info.plist written
# here carries the usage strings (read from scripts/usage-strings.md) and LSUIElement.
#
# SIGNING. With no SIGN_IDENTITY the app is signed ad hoc (`codesign --sign -`). An ad hoc signature has no certificate,
# and its code identity is the hash of this exact build. Every rebuild is therefore a different identity to macOS, so the
# Screen Recording and Accessibility grants may not survive a rebuild and may need to be granted again. This is the
# "A free certificate keeps Screen Recording and Accessibility grants across rebuilds" item in PRD 12, NOT verified. There is
# no signing identity on this Mac yet. With a free Personal Team identity, pass it in SIGN_IDENTITY and compare.
# Find one with: security find-identity -v -p codesigning
#
# This script does not launch the app.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

name="Annote"
bundle_id="com.annote.app"
display_name="Annote"
variant="${1:-}"
case "$variant" in
  "") ;;
  trial) name_dir="AnnoteTrial"; bundle_id="com.annote.trial"; display_name="Annote Trial" ;;
  *) echo "bundle.sh: unknown argument '$variant'. The only one is: trial" >&2; exit 2 ;;
esac
version="$(tr -d '[:space:]' < VERSION)"
if ! [[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then echo "bundle.sh: VERSION must look like 1.2.3, found '$version'" >&2; exit 1; fi
strings_file="scripts/usage-strings.md"
app="build/${name_dir:-$name}.app"

# The usage strings come from one place, so the file and the bundle cannot disagree.
usage() {
  local line
  line="$(grep -m1 "^$1: " "$strings_file" || true)"
  if [ -z "$line" ]; then echo "bundle.sh: $1 is missing from $strings_file" >&2; exit 1; fi
  printf '%s' "${line#"$1: "}"
}
mic="$(usage NSMicrophoneUsageDescription)"
speech="$(usage NSSpeechRecognitionUsageDescription)"
downloads="$(usage NSDownloadsFolderUsageDescription)"

# FAST BUILD (2026-12-17). Two ways to build, chosen by RELEASE:
#   unset   FAST. A debug build with -O, in its own scratch folder (.build-fast). Swift compiles one file at a time instead of the whole
#           module, so changing one file takes about 3 s where a release build takes about 16 s (measured: clean 15.7 s against 28 s).
#           The editor's drawing runs as fast as a release build (39 ms against 38 ms for a preview, measured). The macOS 27.2 SDK stamp is
#           the same (vtool shows sdk 27.2). It is for trying a change. It also carries the `--render-previews` developer flag, because
#           that code is inside `#if DEBUG`, so it must never be shipped.
#   RELEASE=1  the real release build (-O, whole module). scripts/package.sh sets it, and a release is checked below.
# Why its own scratch folder: scripts/check.sh builds plain debug in .build. Changing the flags in one folder makes SwiftPM rebuild
# everything each time (measured: 6 to 12 s each way), so the two builds would undo each other's work.
"$root/scripts/build-core.sh"

if [ "${RELEASE:-}" = "1" ]; then
  config=release; scratch=(); extra=()
  echo "Building release"
else
  config=debug; scratch=(--scratch-path "$root/.build-fast"); extra=(-Xswiftc -O)
  echo "Building fast (debug with -O). Not for release: scripts/package.sh builds the real one."
fi
swift build -c "$config" --product "$name" ${scratch[@]+"${scratch[@]}"} ${extra[@]+"${extra[@]}"}
bin_dir="$(swift build -c "$config" --show-bin-path ${scratch[@]+"${scratch[@]}"})"
if [ ! -x "$bin_dir/$name" ]; then echo "bundle.sh: $bin_dir/$name was not built" >&2; exit 1; fi
# A shipped build must not contain the developer-only flag. The string is only present when `#if DEBUG` code was compiled in.
# `grep -c`, not `grep -q`: with pipefail, -q quits at the first match, `strings` gets SIGPIPE, and the pipeline reads as "not found".
# Measured 2026-12-17: the -q form missed the flag in a debug binary that holds it.
if [ "${RELEASE:-}" = "1" ]; then
  debug_hits="$(strings -a "$bin_dir/$name" | grep -c -- "--render-previews" || true)"
  if [ "$debug_hits" -gt 0 ]; then
    echo "bundle.sh: the release binary contains debug-only code (--render-previews). It was not built as a release." >&2; exit 1
  fi
fi

echo "Writing $app"
rm -rf "$app"
# A half-made bundle must not look like a finished one. If anything below fails, remove it.
trap 'status=$?; if [ $status -ne 0 ]; then rm -rf "$root/$app"; echo "bundle.sh: failed, $app removed" >&2; fi' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/$name" "$app/Contents/MacOS/$name"

# The icon is drawn by the app itself (DockIcon.swift, option 6a of designs/app-icon), so there is no image file to keep in step with it.
iconset="$(mktemp -d)/$name.iconset"
"$bin_dir/$name" --render-icon "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/$name.icns"
rm -rf "$(dirname "$iconset")"

# The welcome step of first run plays the landing page's video from inside the app, so it needs no network. The same two files the page uses.
# A missing file stops the build: a welcome with a gray box would ship without anyone noticing.
for f in showcase.mp4 showcase-poster.jpg; do
  if [ ! -f "assets/$f" ]; then echo "bundle.sh: assets/$f is missing. The welcome step needs it." >&2; exit 1; fi
  cp "assets/$f" "$app/Contents/Resources/$f"
done

plist="$app/Contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier         -string "$bundle_id" "$plist"
plutil -insert CFBundleName               -string "$name" "$plist"
plutil -insert CFBundleDisplayName        -string "$display_name" "$plist"
plutil -insert CFBundleExecutable         -string "$name" "$plist"
plutil -insert CFBundleIconFile           -string "$name" "$plist"
plutil -insert CFBundlePackageType        -string "APPL" "$plist"
plutil -insert CFBundleInfoDictionaryVersion -string "6.0" "$plist"
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion            -string "$version" "$plist"
plutil -insert LSMinimumSystemVersion     -string "14.0" "$plist"
plutil -insert LSUIElement                -bool true "$plist"
plutil -insert NSPrincipalClass           -string "NSApplication" "$plist"
plutil -insert NSHumanReadableCopyright   -string "Copyright (c) 2026 Kyle Tran. MIT License." "$plist"
plutil -insert NSMicrophoneUsageDescription        -string "$mic" "$plist"
plutil -insert NSSpeechRecognitionUsageDescription -string "$speech" "$plist"
plutil -insert NSDownloadsFolderUsageDescription   -string "$downloads" "$plist"
plutil -lint "$plist"

# Which identity signs. An ad hoc signature is the hash of one build, so every rebuild and every update looks like a different app to macOS,
# and a Screen Recording grant made for the old one is left behind (owner, 2026-12-12). A certificate gives every build the same designated
# requirement: the bundle id plus the certificate. Measured 2026-12-12: two builds with different contents, signed with the Apple Development
# certificate, print the same `designated =>` line. So, in order:
#   1. SIGN_IDENTITY, if set ("-" asks for ad hoc on purpose).
#   2. The one Apple Development identity in the keychain, found with `security find-identity`. If there are several the script stops and
#      asks which, because guessing would sign with the wrong one.
#   3. Ad hoc, with a warning that grants will not survive.
# scripts/package.sh sets SIGN_IDENTITY itself (see there), so a release never picks up your personal certificate by accident.
pick_identity() {
  local found count
  found="$(security find-identity -v -p codesigning 2>/dev/null | grep -o '"Apple Development: [^"]*"' | tr -d '"' | sort -u || true)"
  count="$(printf '%s' "$found" | grep -c . || true)"
  if [ "$count" -eq 1 ]; then printf '%s' "$found"
  elif [ "$count" -gt 1 ]; then echo "bundle.sh: $count Apple Development identities found. Set SIGN_IDENTITY to one of:" >&2; printf '  %s\n' "$found" >&2; exit 1
  fi
}
identity="${SIGN_IDENTITY-$(pick_identity)}"
identity="${identity:--}"
if [ "$identity" = "-" ]; then
  echo "Signing ad hoc. A Screen Recording grant will not survive this build (see the header of this script)."
else
  echo "Signing with: $identity"
fi
# --identifier keeps the identifier the same on every build. With an ad hoc signature the code hash still changes.
codesign --force --sign "$identity" --identifier "$bundle_id" "$app"
codesign --verify --strict "$app"

echo "Built $root/$app"
