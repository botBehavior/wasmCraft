#!/usr/bin/env bash
# Build the guest programs for wasm32 and put the boot image where the machine crate embeds it.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/guest"
cargo build --locked --release --target wasm32-unknown-unknown
out="target/wasm32-unknown-unknown/release"
# Example programs ship in the ROM, so every computer can run them.
mkdir -p "$root/rom/examples"
cp "$out/hello.wasm" "$root/rom/examples/hello.wasm"
python3 -I "$root/scripts/bundle-rom.py"
