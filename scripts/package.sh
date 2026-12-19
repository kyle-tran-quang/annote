#!/bin/bash
# Builds the app and packs it for download: dist/Annote-<version>.dmg and dist/Annote-<version>.zip, plus a SHA-256 file.
#
#   scripts/package.sh                          sign ad hoc
#   SIGN_IDENTITY="Apple Development: ..." scripts/package.sh
#
# The version is the one in VERSION. Change it there, run this, then publish with scripts/release.sh.
# The rule (owner, 2026-12-17): each release is the last one with its third number plus one, 1.3.0 then 1.3.1. scripts/check-version.sh enforces it.
# This always builds the real release (RELEASE=1 for bundle.sh). The fast local build is never packaged.
#
# NOT notarized. There is no paid Developer ID (AGENTS.md "Signing and license"), so macOS blocks the first open of a
# downloaded copy. The person opens it once with right-click, Open, or from System Settings, Privacy and Security, Open Anyway.
# That is stated in the README. Do not tell people it opens with a double click.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# The version must be the last release with its third number plus one (owner, 2026-12-17). Checked first, so a wrong VERSION fails before a build.
"$root/scripts/check-version.sh"

name="Annote"
version="$(tr -d '[:space:]' < VERSION)"
app="build/$name.app"
out="dist"
base="$name-$version"

# A release is signed ad hoc unless SIGN_IDENTITY is set on purpose. bundle.sh would otherwise pick up the Apple Development certificate in
# your keychain for a local build, and that certificate's subject (an email, a user id and a name) would travel inside a file anyone can download.
# Checked 2026-12-12 with `codesign -dvv`: the Authority line carries the email. An ad hoc release has no such line, but its identity is the hash
# of that one build, so each update is a new app to macOS and its Screen Recording entry is left behind. The in-app "Reset and allow" button
# clears that entry. A stable release identity needs a certificate you are happy to publish: set SIGN_IDENTITY for it.
export SIGN_IDENTITY="${SIGN_IDENTITY--}"
# RELEASE=1 makes bundle.sh do the real release build. Without it bundle.sh builds the fast one, which carries developer-only code.
RELEASE=1 "$root/scripts/bundle.sh"

built="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
if [ "$built" != "$version" ]; then echo "package.sh: the app says $built but VERSION says $version" >&2; exit 1; fi

rm -rf "$out"; mkdir -p "$out"

# zip: ditto keeps the code signature and resource forks that plain zip can drop.
ditto -c -k --keepParent "$app" "$out/$base.zip"

# dmg: the app next to a shortcut to /Applications, so installing is one drag.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "$name $version" -srcfolder "$stage" -ov -format UDZO "$out/$base.dmg"

(cd "$out" && shasum -a 256 "$base.dmg" "$base.zip" > "$base.sha256")

echo
echo "Packed:"
ls -lh "$out" | tail -n +2
