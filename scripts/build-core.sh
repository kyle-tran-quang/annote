#!/bin/bash
# Builds the Rust core static library (libannote_core.a) as a universal macOS binary
# (Apple Silicon arm64 + Intel x86_64) for deployment target macOS 14.0.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

export PATH="$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0

profile="release"
cargo_flag="--release"
if [ "${CORE_DEBUG:-}" = "1" ]; then
  profile="debug"
  cargo_flag=""
fi

out_dir="$root/bindings/swift/lib"
mkdir -p "$out_dir"

cargo build -p annote-ffi --target aarch64-apple-darwin $cargo_flag
cargo build -p annote-ffi --target x86_64-apple-darwin $cargo_flag

lipo -create \
  "$root/target/aarch64-apple-darwin/$profile/libannote_core.a" \
  "$root/target/x86_64-apple-darwin/$profile/libannote_core.a" \
  -output "$out_dir/libannote_core.a"
