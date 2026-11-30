# Building from source

## The layout

| Folder | |
| --- | --- |
| `mod/` | The Horizon native mod: one Rust crate, with its blocks, items, recipes and textures. |
| `mod/src/machine/` | The computer itself, independent of the game: Wasmtime, the terminal, the sandboxed filesystem, events, networking and the turtle's rules. Its tests boot the real Lua OS. |
| `mod/src/abi.rs` | The [machine interface](machine-interface.md)'s value format, shared by the mod and the SDK. |
| `mod/src/{lib,server,client,...}.rs` | The game side: blocks, block entities, menus, network payloads and rendering. |
| `rom/` | The Lua OS: the BIOS, APIs, programs and help pages. |
| `guest/` | Programs built for `wasm32-unknown-unknown`: the Lua OS (`lua-os`), the Rust SDK (`sdk`) and examples. |
| `guest/vendor/rilua/` | The Lua interpreter, with one fix not yet upstream. See its [README](../guest/vendor/README.md). |
| `examples/` | Lua examples and the Doom build. |
| `scripts/` | Build helpers. |

A Horizon native mod ships as Rust source only, so the ROM and the Lua OS's WebAssembly image are
generated into `mod/src/machine/rom/data.rs` and committed. Rebuild it whenever `rom/` or `guest/lua-os`
changes.

## Requirements

- Rust, through [rustup](https://rustup.rs). `guest/` pins the stable toolchain with the
  `wasm32-unknown-unknown` target, and rustup installs it on first use.
- Python 3, for the scripts.
- The Horizon launcher, to build the mod against the game.

## Build and test

```sh
scripts/build-guests.sh   # build the guests, copy the examples into rom/, regenerate data.rs
scripts/check.sh          # check the guests and run the mod's tests
```

The tests boot real computers with the real ROM: the shell, startup files, the Lua libraries, rednet,
GPS and repeaters, the turtle programs, and running a Rust program.

After editing only `rom/`, `python3 -I scripts/bundle-rom.py` regenerates `data.rs` without rebuilding
the guests.

## Run it in Horizon

The mod pins one Horizon build in `[native]` in `mod/horizon-mod.toml`. Build it into an instance:

```sh
horizon-launcher native-lock mod --update-lock
horizon-launcher native-build mod --instance <instance> --trust-native-code
```

Then start the instance. For a dedicated server, see [Running a server](server.md).

`scripts/align-lock.py` pins the crates the mod shares with the game to the game's versions, when the
launcher refuses a lock that differs.

## The examples

```sh
cd guest
cargo build --release --target wasm32-unknown-unknown -p fleet-dashboard -p fleet-quarry
```

The programs are in `guest/target/wasm32-unknown-unknown/release/`. The Doom example has its own
build script and needs the WASI SDK; see [`examples/doom`](../examples/doom).

## Packaging

The registry and GitHub releases take a `.hmod` package. Install Horizon's mod tool, then build and
check the package from `mod/`:

```sh
cargo install --locked --git https://github.com/horizon-rust/horizon cargo-horizon-mod
cd mod
cargo horizon-mod build
cargo horizon-mod check target/horizon-mod/wasmcraft.hmod
```

Run `scripts/build-guests.sh` and `scripts/check.sh` first, so the package carries a fresh ROM.
