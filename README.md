<p align="center">
  <img src="docs/media/icon.png" width="112" alt="">
</p>

<h1 align="center">wasmCraft</h1>

<p align="center">
  Programmable computers and turtles for <a href="https://github.com/horizon-rust/horizon">Horizon</a>.<br>
  Every computer is a sandboxed WebAssembly machine. Lua comes built in. Everything else compiles to it.
</p>

![A wasmCraft base: a monitor showing a live fleet dashboard, GPS towers, and a turtle building a stone tower](docs/media/hero.jpg)

wasmCraft adds computers, turtles, monitors, disk drives and wireless modems to Horizon, the Rust
rebuild of Minecraft: Java Edition 26.4. Place a computer and it boots into a Lua shell with an editor,
so you can type `turtle.forward()` and watch a robot move. If you've played ComputerCraft, the APIs will
be familiar.

Underneath, each computer is a WebAssembly machine. The Lua OS is just the program it runs by default.
Write a program in Rust or C, build it to `wasm32` on your desktop, and it runs on the same hardware
with the same turtle, modem and monitor APIs. Other languages work too, if their compiler can produce a
standalone module without WASI; [the machine interface](docs/machine-interface.md) says what that takes. Use Lua for quick scripts and
Rust for the long-running, complex programs that run your base.

## See it work

### A fleet on one network

![Three turtles work a lakeside base while a monitor tracks them](docs/media/fleet.webp)

Three turtles work a lakeside base: one digs a quarry, one builds a tower, one fells a row of trees.
Each finds its position with GPS and reports progress over rednet to a control computer, which draws
the fleet on a 5 × 4 monitor wall.

The dashboard and the quarry turtle are **Rust** programs. The builder and the lumberjack are
**Lua** scripts. All four speak the same rednet protocol, so the dashboard can't tell which is which.
Footage at 2× speed. The code is in [`examples/fleet`](examples/fleet).

### Doom, on a computer

![Walking up to a computer, typing "wasm doom.wasm" and playing Doom](docs/media/doom.webp)

The same machine runs [DoomGeneric](https://github.com/ozkl/doomgeneric), compiled from C to
WebAssembly. Walk up to a computer, run `wasm doom.wasm`, and play. Programs can draw full images on
the terminal with `display.present`, and they get keyboard input the same way a Lua program does.
Build it yourself with [`examples/doom`](examples/doom). The footage uses
[Freedoom](https://freedoom.github.io/).

## What's in the box

| | |
| --- | --- |
| **Computers** | A 51 × 19 colour terminal, a shell with aliases and history, a full-screen editor with Lua syntax colouring, and a Lua prompt. Each computer has 1 MB of storage. |
| **Turtles** | 16-slot robots that move, dig, place, attack, drop, pick up, refuel and craft. They equip tools, wireless modems and crafting tables, and know their own position and facing. A turtle keeps running while it moves. Break one and it keeps its ID, label, files, fuel and tools; its inventory drops. |
| **Hibernation** | When a computer's chunk unloads or the server stops, the whole computer is saved mid-program. When it loads again, it carries on exactly where it was: a turtle left digging when everyone logs off finishes the job when someone comes back. |
| **Monitors** | Up to 8 × 6 blocks, joined from single blocks automatically. Text scales from 0.5 to 5, and touches report the character that was touched. |
| **Disk drives** | Floppy disks with 125 KB of storage and a label, mounted as `disk`, `disk2`, and so on. Carry programs between computers. |
| **Wireless modems** | 64-block range, 65,535 channels, rednet, GPS and repeaters. |
| **Redstone** | Digital and analog input and output on all six sides. |
| **WebAssembly** | Run your own WebAssembly programs with `wasm program.wasm`. A Rust SDK covers the terminal, events, turtles, peripherals, rednet and GPS. |
| **Sandboxing** | Each computer runs in [Wasmtime](https://wasmtime.dev) on its own thread, with a 64 MiB memory cap, a storage quota, no Internet access, and a watchdog that stops programs that never yield. |

## Install

wasmCraft is a native Horizon mod. The Horizon launcher compiles it on your machine against the exact
game build it pins, so you need the launcher and an instance on that build (game version 26.4.1, Horizon
revision `ee172b7`).

1. In the Horizon launcher, open **Mods**, search for **wasmCraft**, and install it into an instance.
   Or choose **Add from GitHub** and paste this repository's address.
   The first native mod you install asks you to allow native code. wasmCraft itself runs outside
   Horizon's mod sandbox; the programs your computers run stay inside wasmCraft's.
2. Start the instance and make a world.

To play on a server, the server needs wasmCraft in its engine build and every player needs the same
version. See [Running a server](docs/server.md).

## First steps

Craft a computer from seven stone, a redstone dust and a glass pane:

<table>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td><td rowspan="3">➜</td><td rowspan="3"><img src="docs/media/icons/computer.png" width="32" height="32" alt="Computer" title="Computer"></td></tr>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td><td><img src="https://minecraft.wiki/images/Invicon_Redstone.png" width="32" height="32" alt="Redstone" title="Redstone"></td><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td></tr>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td><td><img src="https://minecraft.wiki/images/Invicon_Glass_Pane.png" width="32" height="32" alt="Glass Pane" title="Glass Pane"></td><td><img src="https://minecraft.wiki/images/Invicon_Stone.png" width="32" height="32" alt="Stone" title="Stone"></td></tr>
</table>

Place it and right-click it. Then try:

```
> help
> programs
> edit hello.lua
> hello
```

`edit` opens the editor; press <kbd>Ctrl</kbd> for its menu (Save, Run, Exit). To stop a program,
**hold** <kbd>Ctrl</kbd>+<kbd>T</kbd> for a second. Hold <kbd>Ctrl</kbd>+<kbd>R</kbd> to reboot and
<kbd>Ctrl</kbd>+<kbd>S</kbd> to shut down.

For a turtle, put a computer in the middle of seven iron ingots with a chest below it:

<table>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td><td rowspan="3">➜</td><td rowspan="3"><img src="docs/media/icons/turtle.png" width="32" height="32" alt="Turtle" title="Turtle"></td></tr>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td><td><img src="docs/media/icons/computer.png" width="32" height="32" alt="Computer" title="Computer"></td><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td></tr>
<tr><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td><td><img src="https://minecraft.wiki/images/Invicon_Chest.png" width="32" height="32" alt="Chest" title="Chest"></td><td><img src="https://minecraft.wiki/images/Invicon_Iron_Ingot.png" width="32" height="32" alt="Iron Ingot" title="Iron Ingot"></td></tr>
</table>

Craft that turtle with a diamond pickaxe to get a Mining Turtle. Right-click it, put coal in its
inventory, then type:

```
> refuel
> tunnel 16
```

[Getting started](docs/getting-started.md) covers every recipe and control.

## Programs in Rust

```rust
use wasmcraft_sdk::{print, turtle};

wasmcraft_sdk::main!(|| {
    turtle::refuel();
    let mut dug = 0;
    while turtle::dig_down() && turtle::down() {
        dug += 1;
    }
    print(&format!("Dug {dug} blocks down."));
});
```

```sh
cargo build --release --target wasm32-unknown-unknown
```

Copy the `.wasm` file into the computer's folder in the world save (`wasmcraft/computer/<id>/`) or onto
a floppy disk, then run `wasm dig.wasm` in game. [Writing programs in Rust](docs/rust.md) covers the
SDK, events, rednet, and building programs that run for hours.

## Documentation

| Guide | |
| --- | --- |
| [Getting started](docs/getting-started.md) | Recipes, controls, the shell, the editor, your first turtle |
| [Lua reference](docs/lua.md) | Every API and event, and how they differ from ComputerCraft |
| [Turtles](docs/turtles.md) | Movement, fuel, tools, inventory, crafting, bundled programs |
| [Peripherals](docs/peripherals.md) | Monitors, disk drives, floppies, redstone |
| [Networking](docs/networking.md) | Modems, channels, rednet, GPS, repeaters |
| [Writing programs in Rust](docs/rust.md) | The SDK, building, deploying, Rust and Lua together |
| [The machine interface](docs/machine-interface.md) | The WebAssembly ABI, for C and other languages |
| [Running a server](docs/server.md) | Installing, storage, limits, security |
| [Building from source](docs/building.md) | Toolchains, tests, packaging |

## Status

This is an alpha. Everything above works and is covered by tests, but expect rough edges, and expect
saved data formats to change before 1.0. Known issues are in the [changelog](CHANGELOG.md).

Not yet: speakers, pocket computers, printers, wired modems and HTTP. Computers have no Internet access
by design.

## License and credits

wasmCraft is licensed under the [Apache License 2.0](LICENSE). If you redistribute it, or a mod or
modpack built from it, keep the [NOTICE](NOTICE) file with it.

- The Lua OS runs on [rilua](https://github.com/wowemulation-dev/rilua) (MIT or Apache-2.0), vendored
  in `guest/vendor/rilua` with one fix for `wasm32`.
- The Doom example's adapter is GPL-2.0-or-later, like DoomGeneric. See
  [`examples/doom/COPYING`](examples/doom/COPYING). Its build fetches DoomGeneric and contains no game
  data.

wasmCraft is an independent project. It is not affiliated with or endorsed by ComputerCraft,
CC: Tweaked, Mojang Studios or Microsoft, and it is not an official Minecraft product.
