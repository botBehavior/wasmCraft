# Changelog

## 0.3.1 (alpha)

- The package carries the full license of [rilua](https://github.com/wowemulation-dev/rilua), the Lua
  interpreter in the default OS. Earlier packages only named it. Nothing else changed.

## 0.3.0 (alpha)

- **For Minecraft 26.4.1** (Horizon revision `ee172b7`). For Minecraft 26.3, stay on 0.2.0.
- Running computers are saved against a crash every five minutes, as documented. wasmCraft counted each
  game tick twice, so it saved them every two and a half.
- Some of wasmCraft's internal types shared names with types in Horizon's mod API, which made
  Horizon's compatibility check report changes that didn't affect it. They're renamed.

Clients and servers must both run 0.3.0. Computers running when a server moves to 0.3.0 boot afresh
once; their files, labels and IDs are kept. Back up your world before moving it to 26.4.1.

## 0.2.0 (alpha)

- **Computers hibernate.** When a computer's chunk unloads, or the server stops, wasmCraft saves the
  whole computer, every program mid-run, and it carries on from exactly there when it loads again. A
  turtle left in the middle of `excavate` when everyone logs off finishes the job when someone comes
  back. Programs get a `wake` event with how long they slept. Running computers are also saved every
  five minutes against a crash. Breaking a computer still shuts it down; the `hibernate` setting
  (`set hibernate off`) turns it off for one computer.
- **Turtles know where they are**: `turtle.getPosition()` gives the turtle's coordinates and
  `turtle.getFacing()` the way it faces.
- **A computer's label is its block's name**, so a labelled turtle's screen shows its label instead of
  "Turtle", as in CC.

Clients and servers must both run 0.2.0. Computers running when a server moves to 0.2.0 boot afresh
once (they weren't saved by 0.1).

## 0.1.1 (alpha)

Fixes for what 0.1.0 got wrong in play.

- **Typing no longer falls behind.** Each key went to the server as its own payload, and the game
  delivers about one a tick; anyone typing at speed built a backlog that made the terminal look frozen
  for seconds at a time. Keys now go once a tick, together.
- **Turtles face away from you when placed**, as in CC. They faced the player, so `tunnel` and
  `go forward` drove back toward you.
- **`turtle.suck()` picks up dropped items** in front of, above or below the turtle when there's no
  container there, as in CC.
- **Help for every program**: `help <program>` had pages for only five topics. `help` also follows
  aliases (`help ls`).

Clients and servers must both run 0.1.1: the terminal's input payload changed.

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
