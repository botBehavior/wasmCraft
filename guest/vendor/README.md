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
- `src/vm/string.rs`: making a string again after it died and before the incremental sweep freed it handed
  out the dead one, which the sweep then freed: strings vanished from live tables (`table.concat` skips
  them silently). It's brought back now, as PUC-Rio does. Tested in `src/vm/gc/collector.rs`.
- `src/vm/gc/collector.rs`, `src/vm/gc/arena.rs`: the estimate that sets the collector's pace never lost the bytes of
  the strings and tables that were freed, so each threshold came out higher than the last until a computer ran out of
  memory. Objects are now counted with their contents, and at most 8 MiB is allocated between collections. Tables that
  grow are counted where they grow (`src/vm/state.rs`, `src/handles.rs`, `src/stdlib/`), and calls to library functions
  check the collector too (`src/vm/execute.rs`). Tested in `src/vm/gc/collector.rs`.

Drop the patch from `../Cargo.toml` once upstream has them.
