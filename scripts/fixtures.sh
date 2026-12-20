#!/bin/bash
# Regenerates the parity fixtures in core/fixtures/ from the Swift code (windows-port-plan.md, sub-task 2).
# The Swift code is the reference: the Rust core must give the same answers. Needs a Mac with Swift.
#
#   scripts/fixtures.sh            writes core/fixtures/
#   scripts/fixtures.sh --check    writes to a temp folder and fails if it differs from core/fixtures/ (for review, not CI: CI has no Swift)
#
# TZ=UTC because the week rules and the file names read the current time zone, and the fixtures are written for UTC.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build --product AnnoteChecks
bin="$(swift build --show-bin-path)/AnnoteChecks"

if [ "${1:-}" = "--check" ]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    cp core/fixtures/README.md "$tmp/README.md" 2>/dev/null || true
    # render/RESULTS.md is measured by the Rust test (tests_render.rs), not generated, so it is kept like the README.
    mkdir -p "$tmp/render" && cp core/fixtures/render/RESULTS.md "$tmp/render/RESULTS.md" 2>/dev/null || true
    TZ=UTC "$bin" --fixtures "$tmp"
    diff -r "$tmp" core/fixtures && echo "Fixtures are up to date."
else
    mkdir -p core/fixtures
    TZ=UTC "$bin" --fixtures core/fixtures
fi
