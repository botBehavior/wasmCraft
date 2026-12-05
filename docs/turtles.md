# Turtles

A turtle is a computer that moves. It has a 39 × 13 terminal, 16 inventory slots, two sides to equip
items on, and a fuel tank. Everything on this page is the `turtle` API, which exists only on turtles.
The [Rust SDK](rust.md) has the same functions in `wasmcraft_sdk::turtle`.

## Placing and opening

A turtle faces away from you when you place it. Right-click it to open its screen: its terminal at
the top, its inventory below that, and yours at the bottom. Hoppers and other mods can reach its
inventory like a chest's.

Break a turtle and it drops as an item that keeps its ID, label, files, fuel and equipped items. Its
inventory drops beside it.

## Moving

| Function | |
| --- | --- |
| `turtle.forward()`, `turtle.back()` | Move one block. |
| `turtle.up()`, `turtle.down()` | |
| `turtle.turnLeft()`, `turtle.turnRight()` | Turn in place. Turning uses no fuel. |
| `turtle.getPosition()` | The turtle's block coordinates: `x, y, z`. |
| `turtle.getFacing()` | The way it faces: `"north"`, `"east"`, `"south"` or `"west"`. |

Every action that changes the world takes 8 game ticks (0.4 seconds) and returns `true`, or `false` and
a reason: `"Movement obstructed"`, `"Out of fuel"`, `"Nothing to dig here"` and so on. Turtles move
through air and fluids. The program keeps running while the turtle moves, so a turtle can travel any
distance in one program.

`getPosition` and `getFacing` are wasmCraft's: a turtle in ComputerCraft has to track where it is
itself, or ask GPS. They answer at once, like the inventory questions.

## Fuel

Each block moved costs one fuel point. A turtle holds up to 20,000.

| Function | |
| --- | --- |
| `turtle.refuel([count])` | Burns up to `count` items from the selected slot (the whole stack by default), but never more than the tank has room for. `refuel(0)` checks whether the slot holds fuel without burning any. A lava bucket leaves an empty bucket. |
| `turtle.getFuelLevel()`, `turtle.getFuelLimit()` | |

| Fuel | Points |
| --- | --- |
| Lava bucket | 1,000 |
| Block of coal | 800 |
| Dried kelp block | 200 |
| Blaze rod | 120 |
| Coal, charcoal | 80 |
| Logs, wood, stems, planks | 15 |
| Wooden slabs | 7 |
| Sticks, bamboo | 5 |

## Digging, placing and attacking

| Function | |
| --- | --- |
| `turtle.dig([side])`, `digUp`, `digDown` | Breaks the block with an equipped tool and collects the drops. `side` picks the tool: `"left"` or `"right"`. |
| `turtle.place()`, `placeUp`, `placeDown` | Places the selected item. |
| `turtle.attack([side])`, `attackUp`, `attackDown` | Hits whatever is there with an equipped tool. |
| `turtle.detect()`, `detectUp`, `detectDown` | Is there a solid block? |
| `turtle.inspect()`, `inspectUp`, `inspectDown` | `true` and the block's `name`, `state` and `tags`, or `false` for air. |
| `turtle.compare()`, `compareUp`, `compareDown` | Is the block the same as the selected item? |

Digging needs an equipped pickaxe, axe, shovel or hoe, of any material. A sword can attack and can dig
what a sword breaks. Drops go into the inventory, starting at the selected slot. What doesn't fit drops
on the ground.

## Inventory

Slots are numbered 1 to 16, left to right and top to bottom.

| Function | |
| --- | --- |
| `turtle.select(slot)`, `turtle.getSelectedSlot()` | |
| `turtle.getItemCount([slot])`, `turtle.getItemSpace([slot])` | |
| `turtle.getItemDetail([slot])` | The item's name and count, or `nil`. |
| `turtle.transferTo(slot [, count])` | Moves items from the selected slot. |
| `turtle.compareTo(slot)` | Do the two slots hold the same item? |
| `turtle.drop([count])`, `dropUp`, `dropDown` | Puts items from the selected slot into the container there, or drops them on the ground. |
| `turtle.suck([count])`, `suckUp`, `suckDown` | Takes items from the container there, or picks up items lying there. |

Inventory questions (`getItemCount`, `getItemDetail`, `getFuelLevel`, `select` and the rest) return
straight away, without waiting for a game tick.

## Equipping

Each turtle has a left and a right side for one item each: a tool (pickaxe, axe, shovel, hoe or sword),
a wireless modem, or a crafting table.

| Function | |
| --- | --- |
| `turtle.equipLeft()`, `turtle.equipRight()` | Swaps the selected item with what's on that side. |
| `turtle.getEquippedLeft()`, `turtle.getEquippedRight()` | |

An equipped wireless modem is a peripheral on that side. Open rednet with `rednet.open("left")` or
`rednet.open(peripheral.getName(peripheral.find("modem")))`.

The tools show on the turtle's sides in the world.

## Crafting

With a crafting table equipped, `turtle.craft([count])` crafts from the 3 × 3 grid in slots 1–3, 5–7
and 9–11, as many times as it can up to `count` (64 by default). Everything else in the inventory has to
be empty. The results go into the inventory, starting at the selected slot.

## Bundled programs

| Program | |
| --- | --- |
| `refuel [count\|all]` | Burns fuel from the inventory. |
| `go <direction> [distance] ...` | Moves. Directions are `forward`, `back`, `up`, `down`, `left` and `right`. `go forward 3 up 2` works. |
| `turn left\|right [count]` | |
| `tunnel <length>` | Digs a tunnel 3 wide and 2 high, collecting what it mines. |
| `excavate <diameter>` | Digs a square shaft down until it hits something it can't dig, then comes back up and empties its inventory into a chest behind where it started. |
| `craft [count\|all]` | Crafts with an equipped crafting table. |
| `equip <slot> <left\|right>`, `unequip <left\|right>` | |
| `dance` | Dances. Hold <kbd>Ctrl</kbd>+<kbd>T</kbd> to stop. |

Their source is in `/rom/programs/turtle`, and it's a good place to start reading.

## Long jobs

A turtle works only while its chunk is loaded. When the chunk unloads, or the server stops, the turtle
hibernates: its program is saved mid-job, and when the chunk loads again it carries on exactly where it
was, with its fuel, inventory and position as they were. A turtle left digging in a pit when everyone
logs off finishes when someone comes back near it. See
[Keeping programs running](getting-started.md#keeping-programs-running) for when a computer boots
afresh instead.
