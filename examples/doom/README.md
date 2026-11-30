# Doom on a wasmCraft computer

![Walking up to a computer and playing Doom](../../docs/media/doom.webp)

This example compiles [DoomGeneric](https://github.com/ozkl/doomgeneric), a portable build of the Doom
engine, from C to WebAssembly and runs it on an in-game computer. Nothing in wasmCraft knows about Doom.
It's an ordinary program that uses the [machine interface](../../docs/machine-interface.md): it draws
frames with `display.present`, reads keys from events, and loads its WAD from the computer's files.

Each frame goes to the screen as Doom draws it: 320 × 200 palette indices with a 256-colour palette and
a 4:3 aspect, about 65 KB a frame. Players' clients expand the palette and scale the picture.

## Build

You need the [WASI SDK](https://github.com/WebAssembly/wasi-sdk/releases). This was tested with
version 27.0. The script fetches DoomGeneric at a pinned revision and compiles it with the adapter in
this folder into one module:

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./examples/doom/build.sh
```

The result is `examples/doom/build/doom.wasm`. Only the compiler and its C headers come from the WASI SDK.
The program imports nothing but wasmCraft's interface; [`libc.c`](libc.c) supplies the few C library
functions Doom needs.

## Install

Doom needs a game data file, an IWAD, which this repository doesn't include.
[Freedoom](https://freedoom.github.io/) is free; this was tested with Freedoom Phase 1 v0.13.0
(`freedoom1.wad`).

1. Place a computer and run `id` to see its ID.
2. In the world folder, copy `doom.wasm` and the IWAD into `wasmcraft/computer/<id>/`. Name the IWAD
   `doom.wad`. It's larger than a computer's storage quota, which is why it goes in through the world
   folder.
3. On the computer, run:

   ```
   > wasm doom.wasm
   ```

The game starts in the first level with sound off and saving disabled.

| Key | Does |
| --- | --- |
| <kbd>W</kbd> <kbd>S</kbd> or <kbd>Up</kbd> <kbd>Down</kbd> | Move |
| <kbd>A</kbd> <kbd>D</kbd> or <kbd>Left</kbd> <kbd>Right</kbd> | Turn |
| <kbd>Z</kbd> <kbd>C</kbd> | Strafe |
| <kbd>Space</kbd> or <kbd>Ctrl</kbd> | Fire |
| <kbd>E</kbd> | Open doors, press switches |
| <kbd>Shift</kbd> | Run |
| <kbd>1</kbd>–<kbd>7</kbd> | Weapons |
| <kbd>Tab</kbd> | Map |
| <kbd>M</kbd> | Doom's menu (<kbd>Esc</kbd> closes the terminal) |
| <kbd>Y</kbd> <kbd>N</kbd> | Answer Doom's questions |
| Hold <kbd>Ctrl</kbd>+<kbd>T</kbd> | Quit to the shell |

Use matching wasmCraft versions on the server and on players' clients.

## Test without the game

[`smoke.cjs`](smoke.cjs) runs the module in Node.js with a stand-in for the machine. It checks that the
module imports only wasmCraft's interface, that it presents complete indexed frames with a palette and a
4:3 aspect, and that it keeps drawing after keyboard input:

```sh
node examples/doom/smoke.cjs examples/doom/build/doom.wasm /path/to/freedoom1.wad
```

## License

The adapter ([`platform.c`](platform.c), [`libc.c`](libc.c)) and the compiled `doom.wasm` are
GPL-2.0-or-later, like DoomGeneric. See [COPYING](COPYING). The rest of wasmCraft is Apache-2.0.
