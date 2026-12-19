#!/bin/bash
# The release version rule (owner, 2026-12-17). Called by scripts/package.sh and scripts/release.sh.
#
#   Every release bumps the THIRD number by one: 1.3.0 is followed by 1.3.1, then 1.3.2, and 1.2.x would go to 1.2.(x+1).
#   The first and second numbers change only when the owner says so. An agent never picks a bigger bump itself.
#
# VERSION must be three numbers and must be exactly the newest release tag with its third number plus one.
# To make a bigger jump the owner asked for (1.4.0, 2.0.0), run with ALLOW_BIGGER_BUMP=1. The version must still be newer than the last release.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

version="$(tr -d '[:space:]' < VERSION)"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "check-version.sh: VERSION must be three numbers like 1.3.1, found '$version'" >&2; exit 1
fi

# Newest release tag, compared as numbers (1.3.10 is after 1.3.9). No tag yet means there is nothing to compare with.
last="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1 || true)"
if [ -z "$last" ]; then echo "check-version.sh: no release tag yet, $version is accepted."; exit 0; fi
last="${last#v}"

IFS=. read -r a b c <<< "$last"
expected="$a.$b.$((c + 1))"
if [ "$version" = "$expected" ]; then echo "check-version.sh: $version follows $last."; exit 0; fi

if [ "${ALLOW_BIGGER_BUMP:-}" = "1" ]; then
  IFS=. read -r x y z <<< "$version"
  if (( x > a || (x == a && y > b) || (x == a && y == b && z > c) )); then
    echo "check-version.sh: $version is a bigger jump than the rule ($expected), allowed by ALLOW_BIGGER_BUMP=1."; exit 0
  fi
  echo "check-version.sh: $version is not newer than the last release, $last." >&2; exit 1
fi

if [ "$version" = "$last" ]; then
  echo "check-version.sh: VERSION is still $last, the last release. The next release is $expected. Change VERSION first." >&2
else
  echo "check-version.sh: VERSION is $version, the last release is $last. The rule is the third number plus one: $expected." >&2
  echo "  Only the owner picks a bigger bump. If they asked for $version, run with ALLOW_BIGGER_BUMP=1." >&2
fi
exit 1
