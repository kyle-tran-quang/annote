#!/bin/bash
# Builds, then runs the checks. Exits non-zero if the build fails or any check fails.
# AnnoteChecks is a plain executable, not an XCTest target, because XCTest needs the Xcode license (sudo) on this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-core.sh
swift build --product AnnoteChecks
bin_dir="$(swift build --show-bin-path)"
"$bin_dir/AnnoteChecks"
