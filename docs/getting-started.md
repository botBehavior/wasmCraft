# Getting started

This guide takes you from an empty inventory to a turtle that digs for you. It assumes wasmCraft is
installed (see the [README](../README.md#install)).

## Recipes

All recipes are in the crafting table's redstone tab.

**Computer**

```
Stone   Stone       Stone
Stone   Redstone    Stone
Stone   Glass Pane  Stone
```

**Turtle**

```
Iron Ingot  Iron Ingot  Iron Ingot
Iron Ingot  Computer    Iron Ingot
Iron Ingot  Chest       Iron Ingot
```

**Monitor**

```
Stone   Stone       Stone
Stone   Glass Pane  Stone
Stone   Stone       Stone
```

**Wireless Modem**

```
Stone   Stone       Stone
Stone   Ender Pearl Stone
Stone   Stone       Stone
```

**Disk Drive**

```
Stone   Stone     Stone
Stone   Redstone  Stone
Stone   Redstone  Stone
```

**Floppy Disk**: paper and redstone, anywhere in the grid.

**Equipped turtles**: put a turtle and one of these anywhere in the grid to get a turtle with it already
equipped.

| Add | Get |
| --- | --- |
| Diamond Pickaxe | Mining Turtle |
| Diamond Axe | Felling Turtle |
| Diamond Shovel | Digging Turtle |
| Diamond Hoe | Farming Turtle |
| Diamond Sword | Melee Turtle |
| Crafting Table | Crafty Turtle |
| Wireless Modem | Wireless Turtle |

You can also equip and unequip items on a turtle later, with `equip` and `unequip` or from a program.

## Your first computer

Place a computer and right-click it. The terminal opens and the computer boots. The prompt is the **shell**. Type a program's name to run it. Some to start with:

| Command | Does |
| --- | --- |
| `help` | Lists help pages. `help edit`, `help turtle` and `help wasm` have more. |
| `programs` | Lists every program you can run. |
| `list`, `cd`, `mkdir` | Move around the filesystem. Folders show in green. |
| `edit <file>` | Opens the editor. |
| `lua` | An interactive Lua prompt. Type an expression to see its value; `exit()` leaves. |
| `label set <name>` | Names the computer. The name shows on the terminal and on the dropped item. |
| `id` | Shows the computer's ID and label. |
| `copy`, `move`, `rename`, `delete`, `type` | Work with files. `cp`, `mv`, `rm`, `ls` and `cat` work too. |

Programs are Lua files. `hello` runs `hello.lua` from the current folder, then from the shell's path,
which includes the built-in programs in `/rom/programs`.

### Controls

| Key | Does |
| --- | --- |
| <kbd>Esc</kbd> | Closes the terminal. The computer keeps running. |
| Hold <kbd>Ctrl</kbd>+<kbd>T</kbd> | Stops the running program. |
| Hold <kbd>Ctrl</kbd>+<kbd>R</kbd> | Reboots. |
| Hold <kbd>Ctrl</kbd>+<kbd>S</kbd> | Shuts down. Right-click to turn it on again. |
| <kbd>Ctrl</kbd>+<kbd>V</kbd> | Pastes text from your clipboard. |
| <kbd>Up</kbd> / <kbd>Down</kbd> | Steps through the shell's history. |

The <kbd>Ctrl</kbd> shortcuts need a one-second hold, so a program can still use <kbd>Ctrl</kbd> on its
own.

### Writing a program

```
> edit hello.lua
```

The editor colours Lua as you type. Here it has one of the built-in turtle programs open:

![The editor showing tunnel.lua with syntax colouring](media/editor.png)

Type a program:

```lua
term.setTextColor(colors.yellow)
print("Hello from " .. (os.getComputerLabel() or "a computer"))
for i = 3, 1, -1 do
  print(i .. "...")
  sleep(1)
end
```

Press <kbd>Ctrl</kbd> to open the editor's menu, choose **Save**, then **Exit**. Run it with `hello`.

A file named `startup.lua` runs every time the computer boots. Computers boot when you turn them on,
when their chunk loads, and when the server starts, so `startup.lua` is how a program keeps running
for good. See [Keeping programs running](#keeping-programs-running).

## Your first turtle

Craft a Mining Turtle and place it. A turtle faces you when you place it, so `forward` moves it toward
you. Place it from the side you want it to head toward.

Right-click it. A turtle's screen has its terminal and its 16-slot inventory above yours. Put some coal
in its inventory, then type:

```
> refuel
> go forward 3
> go back 3
> tunnel 8
```

Turtles burn fuel to move: one point per block. Coal gives 80 points and a block of coal gives 800.
`refuel` burns what's in the selected slot. `tunnel 8` digs a tunnel three wide, two high and eight
long, and picks up everything it mines.

You can do the same from the `lua` prompt:

```lua
lua> turtle.refuel()
lua> turtle.forward()
lua> turtle.dig()
lua> turtle.inspect()
```

[Turtles](turtles.md) covers movement, tools, inventory and crafting in full.

## Peripherals

Blocks that touch a computer are its peripherals. Place them on any side; there are no cables.

- A **monitor** shows a program's output. Place several in a flat rectangle and they join into one
  screen. `monitor right hello` runs `hello` with its output on the monitor on the right.
- A **disk drive** takes a floppy disk. Right-click with a floppy to insert it. The disk shows up as
  the `disk` folder.
- A **wireless modem** lets the computer talk to other computers within 64 blocks.

`peripherals` lists what's attached. See [Peripherals](peripherals.md) and
[Networking](networking.md).

## Keeping programs running

A running computer stops when its chunk unloads or the server stops. When the chunk loads again, or the
server starts, the computer boots and runs `startup.lua`.

So a long job, like a turtle digging a quarry, should:

1. Start from `startup.lua`.
2. Save its progress to a file as it goes.
3. Read that file when it starts, and carry on from there.

[`examples/resume.lua`](../examples/resume.lua) is a tunnel that does exactly this.

## Next steps

- [Lua reference](lua.md): every API and event.
- [Writing programs in Rust](rust.md): compile real programs to WebAssembly.
- [`examples/fleet`](../examples/fleet): the turtle fleet from the README, in Rust and Lua.
