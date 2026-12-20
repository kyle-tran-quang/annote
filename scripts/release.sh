#!/bin/bash
# Publishes what scripts/package.sh built as a GitHub release. The in-app "Check for updates" reads the newest release,
# so this is how an update reaches people.
#
#   scripts/release.sh "One line on what changed"
#
# Needs the GitHub CLI signed in to github.com (gh auth login), and everything committed and pushed.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# The version must be the last release with its third number plus one (owner, 2026-12-17). Checked again here, because dist/ may be older than VERSION.
"$root/scripts/check-version.sh"

repo="kyle-tran-quang/annote"
version="$(tr -d '[:space:]' < VERSION)"
tag="v$version"
base="Annote-$version"
notes="${1:?release.sh: give a one-line note, for example: scripts/release.sh \"Fixes the hot corner\"}"

for f in "$base.dmg" "$base.zip" "$base.sha256"; do
  [ -f "dist/$f" ] || { echo "release.sh: dist/$f is missing. Run scripts/package.sh first." >&2; exit 1; }
done
if [ -n "$(git status --porcelain)" ]; then echo "release.sh: commit your changes first." >&2; exit 1; fi
gh auth status --hostname github.com >/dev/null 2>&1 || { echo "release.sh: run 'gh auth login --hostname github.com' first." >&2; exit 1; }

git push origin HEAD
GH_HOST=github.com gh release create "$tag" "dist/$base.dmg" "dist/$base.zip" "dist/$base.sha256" \
  --repo "$repo" --title "Annote $version" --notes "$notes

Mac: right-click Annote, then Open the first time. The app is not notarized.

Windows: the installer is attached a few minutes after this release by the Windows release workflow. It is not signed, so Windows shows \"Windows protected your PC\". Choose More info, then Run anyway."
echo "Released $tag"
