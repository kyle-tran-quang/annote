#!/bin/bash
# Builds the app and packs it for download: dist/Annote-<version>.dmg and dist/Annote-<version>.zip, plus a SHA-256 file.
#
#   scripts/package.sh                          sign ad hoc
#   SIGN_IDENTITY="Apple Development: ..." scripts/package.sh
#
# The version is the one in VERSION. Change it there, run this, then publish with scripts/release.sh.
#
# NOT notarized. There is no paid Developer ID (AGENTS.md "Signing and license"), so macOS blocks the first open of a
# downloaded copy. The person opens it once with right-click, Open, or from System Settings, Privacy and Security, Open Anyway.
# That is stated in the README. Do not tell people it opens with a double click.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

name="Annote"
version="$(tr -d '[:space:]' < VERSION)"
app="build/$name.app"
out="dist"
base="$name-$version"

"$root/scripts/bundle.sh"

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
