# Writing programs in Rust

Every wasmCraft computer is a WebAssembly machine, and the Lua OS is only the program it runs by
default. A Rust program compiled to `wasm32-unknown-unknown` runs on the same machine, in the same
sandbox, with the same terminal, turtle, peripherals and network.

Lua is the quick way in: type a script at the terminal and run it. Rust is for the programs you want to
leave running: a quarry that unloads itself when it's full, a dashboard that tracks a fleet, a
pathfinder, a storage system. You get the compiler's checks before anything runs, real data structures,
crates from the ecosystem, and code that runs many times faster than an interpreter.

![A Rust program running on a computer](media/rust-hello.png)

## Set up

You need Rust (from [rustup](https://rustup.rs)) and the WebAssembly target:

```sh
rustup target add wasm32-unknown-unknown
```

Make a library crate:

```sh
cargo new --lib dig
cd dig
```

and set up `Cargo.toml`:

```toml
[package]
name = "dig"
version = "0.1.0"
edition = "2024"

[lib]
crate-type = ["cdylib"]

[dependencies]
wasmcraft-sdk = { git = "https://github.com/botBehavior/wasmCraft", tag = "v0.1.0" }

[profile.release]
opt-level = "s"
lto = true
panic = "abort"
```

The release profile keeps programs small; the fleet dashboard is under 90 KB.

## Your first program

`src/lib.rs`:

```rust
use wasmcraft_sdk::colours::{WHITE, YELLOW};
use wasmcraft_sdk::{print, pull_named, sleep, term, Value};

wasmcraft_sdk::main!(|| {
    term::set_text_colour(YELLOW);
    print("Hello from Rust!");
    term::set_text_colour(WHITE);
    for n in (1..=3).rev() {
        print(&format!("{n}..."));
        sleep(0.5);
    }
    print("Press any key.");
    let event = pull_named("char");
    let key = event.get(1).and_then(Value::as_str).unwrap_or("?");
    print(&format!("You pressed {key}."));
});
```

`main!` declares the entry point, `wc_main`, that the machine calls. Build it:

```sh
cargo build --release --target wasm32-unknown-unknown
```

The program is `target/wasm32-unknown-unknown/release/dig.wasm`.

## Put it on a computer

Computers can't download files, so you copy the program into the world:

- **Into a computer.** Each computer's files are in the world folder, under `wasmcraft/computer/<id>/`.
  Run `id` on the computer to see its ID. In single player the world folder is in your instance's
  `saves` folder. On a server it's the server's world folder.
- **Onto a floppy.** Floppies are under `wasmcraft/disk/<id>/`. Put the floppy in a drive and the
  program is in `/disk`, ready to copy to any computer.

Then run it:

```
> wasm dig.wasm
```

The program takes over the computer. When it ends, the computer shows *Program finished* and goes back
to the shell. To run it every time the computer boots, put this in `startup.lua`:

```lua
shell.run("wasm", "dig.wasm")
```

The built-in example is in every computer's ROM: `wasm /rom/examples/hello.wasm`.

## The SDK

`wasmcraft_sdk` is a thin layer over the [machine interface](machine-interface.md). Its pieces:

| | |
| --- | --- |
| `main!` | Declares the program's entry point. |
| `print`, `term` | The terminal: write, clear, cursor, size, scroll, colours. |
| `colours` | The 16 colour indices: `WHITE`, `ORANGE`, ... `BLACK`, in Lua's order. |
| `pull`, `pull_named` | Wait for the next event, or the next one with a given name. |
| `sleep`, `start_timer`, `is_timer` | Timers. |
| `computer_id`, `computer_label`, `epoch_ms`, `time_of_day` | |
| `turtle` | Every turtle action and query: `forward`, `dig_down`, `inspect`, `select`, `item_count`, `refuel`, `fuel_level` and the rest. Slots are 1 to 16, as in Lua. |
| `peripheral` | Attached blocks by side: `names`, `kind`, `find`, `call`, and `Monitor` for drawing on monitors. |
| `rednet` | Rednet messages, compatible with Lua's `rednet`. |
| `gps` | `locate`, compatible with Lua's GPS hosts. |
| `call`, `Value` | Any device method, with arguments and results as `Value`s. |

Run `cargo doc --open` in your project for the full API.

### Values

Everything that crosses into the machine is a `Value`: `Nil`, `Bool`, `Number`, `String` (bytes) or
`Table` (key and value pairs, like a Lua table). `Value::from` converts Rust numbers, strings and bools.
`Value::list` makes a Lua-style list. `field("name")`, `as_str()`, `as_number()` and `list_items()` read
them back.

```rust
let report = Value::Table(vec![
    (Value::from("name"), Value::from("Digger")),
    (Value::from("dug"), Value::from(42)),
]);
```

### Events

A program runs until it returns. To react to the world it waits for events, one at a time:

```rust
loop {
    let event = pull();
    match event.first().and_then(Value::as_str) {
        Some("char") => { /* a key was typed */ }
        Some("redstone") => { /* an input changed */ }
        Some("terminate") => return,
        _ => {}
    }
}
```

The events are the ones listed in the [Lua reference](lua.md#events), with the same parameters.

**Handle `terminate`.** Holding <kbd>Ctrl</kbd>+<kbd>T</kbd> sends your program a `terminate` event;
it's up to the program to stop. `pull_named` and `sleep` skip events they aren't waiting for, including
`terminate`. If a program won't stop, hold <kbd>Ctrl</kbd>+<kbd>R</kbd> to reboot the computer.

**Yield at least every 7 seconds.** A program that runs for 7 seconds without waiting for an event is
stopped with *Too long without yielding*. Waiting on a timer, an event or a turtle action counts. A long
calculation should `sleep(0.0)` now and then.

### Turtles

Turtle actions that change the world take 8 game ticks. The SDK waits for them and returns whether
they worked. Queries return at once.

```rust
use wasmcraft_sdk::turtle;

turtle::select(1);
turtle::refuel();
while turtle::detect() {
    turtle::dig();
}
if !turtle::forward() {
    print("Blocked");
}
```

Events that arrive while a turtle action is running are kept for your next `pull`.

### Monitors

```rust
use wasmcraft_sdk::colours::*;
use wasmcraft_sdk::peripheral::Monitor;

let Some(monitor) = Monitor::find() else { return print("Attach a monitor.") };
monitor.set_text_scale(1.0);
monitor.set_background_colour(BLACK);
monitor.clear();
monitor.put(2, 2, "Hello, monitor", YELLOW, BLACK);
```

### Rednet and GPS

`Rednet` speaks the same protocol as Lua's `rednet` API, so a Rust program and a Lua program on
different computers can message each other. A WebAssembly program runs in place of the Lua OS, so
nothing listens for rednet in the background: pass each event you pull to `Rednet::handle`, or let
`Rednet::receive` do the pulling.

```rust
use wasmcraft_sdk::rednet::Rednet;
use wasmcraft_sdk::{gps, pull, Value};

let here = gps::locate(2.0);   // Some([x, y, z]) with four GPS hosts in range

let Some(mut rednet) = Rednet::find() else { return };
rednet.broadcast(Value::from("hello"), Some("greetings"));

loop {
    let event = pull();
    if let Some(m) = rednet.handle(&event) {
        // m.sender, m.message, m.protocol
    }
}
```

`gps::locate` and `Rednet::receive` drop the other events that arrive while they wait.

## A real program: the fleet

[`examples/fleet`](../examples/fleet) is the scene from the README: two Rust programs and two Lua
scripts on one rednet network.

- [`fleet-dashboard`](../guest/examples/fleet-dashboard/src/lib.rs) listens for turtles on the
  `fleet` protocol and draws them on a monitor. It picks the largest text scale that fits, greys out
  turtles that go quiet, and forgets them after 30 seconds.
- [`fleet-quarry`](../guest/examples/fleet-quarry/src/lib.rs) digs a pit layer by layer. It tracks its
  own position from its moves, takes one GPS fix at the start and works out its heading from its first
  step, so every report carries world coordinates without asking GPS again. When it's full or low on
  fuel it climbs out, burns any coal it dug, empties into a chest and goes back to where it stopped.

The Lua turtles beside them send the same table, so the dashboard treats them all alike.

## Other languages

A program in another language runs if its compiler can build a standalone `wasm32` module that imports
only wasmCraft's functions. [The machine interface](machine-interface.md) describes it, and [`examples/doom`](../examples/doom)
is a C program built with the WASI SDK.
