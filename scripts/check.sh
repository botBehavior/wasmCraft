#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
(cd guest && cargo check --locked --workspace --target wasm32-unknown-unknown)
cargo test --locked --manifest-path mod/Cargo.toml
