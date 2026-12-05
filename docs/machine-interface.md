# The machine interface

This page is for writing programs in languages other than Rust, or a new SDK. If you write Rust, the
[SDK](rust.md) does all of this for you.

A wasmCraft computer runs one WebAssembly module at a time, in [Wasmtime](https://wasmtime.dev). The Lua
OS is such a module, and so is any program started with `wasm` or `os.exec`. Every module gets the
same interface: three imported functions and a byte format for values.

This is interface version 0. It may change before wasmCraft 1.0.

## The module

A program is a `wasm32` module that:

- **exports** `memory` and a function `wc_main()` with no parameters and no results. The machine calls
  `wc_main` once; the program ends when it returns.
- **imports** only from the module `wc`. There's no WASI: no files, clock or randomness except through
  the calls below. The [Doom example](../examples/doom) shows how to stand in for a C library on top of
  them.

Rust (`wasm32-unknown-unknown`, through the SDK) and C (clang, as in the Doom example) are known to work.
Any other compiler that can build a freestanding `wasm32` module should work. Toolchains whose output
expects WASI or a JavaScript host, as Go and Emscripten builds usually do, need those imports replaced
first.

## Imports

```c
// Call `method` on `device`, with arguments encoded as below. Returns the length of the reply.
int32_t call(const char *device, size_t device_len,
             const char *method, size_t method_len,
             const char *args, size_t args_len);

// Wait for the next event. Returns the length of the encoded event.
int32_t pull(void);

// Copy the last reply or event into memory at `ptr`, which must have room for it.
void take(void *ptr);
```

So a call is: encode the arguments, `call`, allocate the returned length, `take`, decode. In C:

```c
#define WC_IMPORT(name) __attribute__((import_module("wc"), import_name(#name)))
WC_IMPORT(call) int32_t wc_call(const char *, size_t, const char *, size_t, const char *, size_t);
WC_IMPORT(pull) int32_t wc_pull(void);
WC_IMPORT(take) void wc_take(void *);
```

## Values

Values are Lua's types, in a compact text format:

| Value | Encoding | Example |
| --- | --- | --- |
| nil | `_` | `_` |
| true, false | `T`, `F` | `T` |
| number | `n`, the number, `;` | `n42;`, `n-0.5;`, `n1e100;` |
| string | `s`, the length in bytes, `:`, the bytes | `s5:hello` |
| table | `{`, then key and value pairs, then `}` | `{s1:xn1;s1:yn2;}` is `{ x = 1, y = 2 }` |

A list is a table with keys 1, 2, 3...: `{n1;s1:an2;s1:b}` is `{ "a", "b" }`. Strings are bytes and can
hold anything. Tables can nest up to 128 deep.

Call arguments, results and events are sequences of values written one after another. The arguments
to `setCursorPos(3, 7)` are `n3;n7;`.

## Replies

A reply to `call` starts with one byte:

| | |
| --- | --- |
| `O` | Success. The results follow, as a sequence of values. |
| `E` | Failure. An error message follows, as plain bytes. |
| `P` | Pending. A task ID follows, as decimal digits. |

A **pending** reply means the call changes the world and finishes on a later game tick, like a turtle
moving. The result arrives later as a `task_complete` event: the task ID, `true` or `false`, then the
results or the error message. Keep any other events that arrive while you wait; they belong to the
program.

## Events

`pull` blocks until an event arrives, then returns its encoding: the event's name as a string, then its
parameters. The events and their parameters are listed in the [Lua reference](lua.md#events).

A program must `pull` at least once every 7 seconds of game time. One that runs longer without pulling
is stopped with *Too long without yielding*.

## Devices

| Device | Methods |
| --- | --- |
| `term` | The terminal methods in the [Lua reference](lua.md#term): `write`, `blit`, `setCursorPos`, `getSize`, the colour methods... Colours are bit flags (white is 1, black is 32768). |
| `display` | `present(width, height, pixels [, options])` and `clear()`. See [display](lua.md#display). |
| `fs` | `list`, `exists`, `isDir`, `isReadOnly`, `getSize`, `getFreeSpace`, `getCapacity`, `getDrive`, `makeDir`, `delete`, `move`, `copy`, `attributes`, `readFile(path)` (the whole file as a string) and `writeFile(path, bytes [, append])`. |
| `os` | `getComputerID`, `getComputerLabel`, `setComputerLabel`, `isTurtle`, `clock`, `epoch`, `getTime`, `getDay`, `startTimer`, `cancelTimer`, `setAlarm`, `cancelAlarm`, `queueEvent`, `shutdown`, `reboot` and `exec(path)`. |
| `redstone` | `getInput`, `getOutput`, `setOutput`, `getAnalogInput`, `getAnalogOutput`, `setAnalogOutput`, by side. |
| `peripheral` | `getNames`, `getType(side)`, `getMethods(side)`, `call(side, method, ...)`. |
| `turtle` | The functions in [Turtles](turtles.md). Actions return pending replies; queries answer at once. |

`os.exec(path)` replaces the running program with another module from the filesystem. When that one
ends, the computer boots the Lua OS again.

## Hibernation

The Lua OS can be saved whole and carried on later (see
[Keeping programs running](getting-started.md#keeping-programs-running)). It runs its event loop in
Rust, so while it waits in `pull` nothing is on the call stack and linear memory is its entire state.
The machine saves that memory there, and to carry on, gives a fresh instance the memory back and calls
its export `wc_resume()` in place of `wc_main`, which goes straight back to the loop's `pull`.

Programs started with `wasm` or `os.exec` aren't saved yet: their computer boots afresh when it loads.

## Limits

| | |
| --- | --- |
| Memory | 64 MiB. Growing past it fails as `memory.grow` failing. |
| Time without pulling | 7 seconds. |
| Event queue | 256 events. Later events are dropped until the program pulls. |
| Images | Up to 1024 pixels a side and 1 MiB of pixel data per `display.present`. |
