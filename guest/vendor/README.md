# Vendored crates

## rilua 0.1.27

[rilua](https://github.com/wowemulation-dev/rilua) (MIT OR Apache-2.0, licences alongside), the Lua
5.1 interpreter of the default OS. The crate's `src/`, licences and manifest are copied unchanged
except for the following (examples, tests and benches aren't vendored, so their targets and
dev-dependencies are dropped from `Cargo.toml`):

- `src/compiler/lexer.rs`: hex literals such as `0xFF` lexed as "malformed number" on wasm32. The hex
  check ran after the decimal digit loop, which stops at the `x`, so it never matched, and the
  number fell through to rilua's pure-Rust `strtod`, which has no hex support. (Native builds hide
  this because libc's `strtod` parses hex.)

Drop the patch from `../Cargo.toml` once upstream has the fix.
