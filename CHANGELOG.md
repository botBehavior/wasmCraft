# Changelog

## 0.1.0 (alpha)

The first public release, for Horizon on Minecraft 26.3 (Horizon revision `f1bb66f`).

### Computers

- Computers with a 51 × 19 colour terminal, booting wasmCraft OS: a Lua 5.1 environment modelled on
  ComputerCraft, with a shell, an editor with syntax colouring, a Lua prompt and help pages.
- Lua APIs: `os`, `term`, `fs`, `io`, `textutils`, `settings`, `parallel`, `peripheral`, `redstone`,
  `rednet`, `gps`, `disk`, `window`, `paintutils`, `vector`, `colors`, `keys`, `bit32`, `bit`, `utf8`
  and `shell`. In-game clocks and alarms.
- `display.present` draws indexed or RGBA images on the terminal.
- 1 MB of storage per computer. Labels, IDs and files survive breaking and placing a computer again.

### WebAssembly

- Every computer is a Wasmtime machine. `wasm <file>` and `os.exec` run WebAssembly programs built
  against the machine interface, in place of the OS.
- The Rust SDK, `wasmcraft-sdk`: terminal, events, timers, turtles, peripherals, monitors, rednet and
  GPS, compatible with the Lua APIs.
- Examples: a Rust hello world in every computer's ROM, the [fleet](examples/fleet) (a Rust dashboard
  and quarry beside Lua turtles), and [Doom](examples/doom) compiled from C.

### Turtles

- Move, dig, place, attack, detect, inspect, compare, drop, suck, refuel, transfer and craft.
- Equip tools, wireless modems and crafting tables on either side. Pre-equipped turtle recipes.
- A turtle keeps running while it moves, and keeps its ID, label, files, fuel and tools when broken.
- Programs: `tunnel`, `excavate`, `go`, `turn`, `refuel`, `craft`, `equip`, `unequip`, `dance`.

### Peripherals and networking

- Monitors up to 8 × 6 blocks, with text scale and touch.
- Disk drives and floppy disks with 125 KB of storage.
- Wireless modems (64 blocks), rednet, GPS, repeaters and `chat`.
- Redstone input and output, digital and analog, on every side.

### Limitations

- No HTTP, speakers, printers, pocket computers, wired modems or cables.
- No `peripheral` and `peripheral_detach` events.
- Lua 5.1 syntax: no `goto` or `\x` escapes.
- A computer stops when its chunk unloads and boots again when it loads, running `startup.lua`. Running
  programs don't resume where they were.
- Servers don't check that players have the same wasmCraft version.
- Saved data formats may change before 1.0.
