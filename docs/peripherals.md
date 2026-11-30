# Peripherals

A peripheral is a block touching a computer or turtle. There are no cables: place a monitor, disk drive
or wireless modem against any side and the computer can use it straight away. A turtle can also equip a
wireless modem (see [Turtles](turtles.md#equipping)).

Sides are named from the computer's point of view: `front` is the face with the screen, and `left` and
`right` are as you'd see them standing behind it. `peripherals` lists what's attached.

```lua
local monitor = peripheral.find("monitor")
local drive = peripheral.wrap("left")
print(peripheral.getType("top"))   --> modem
```

## Monitors

![A 5 × 4 monitor wall running the fleet dashboard](media/dashboard.jpg)

A monitor is a screen in the world. Place monitors side by side, all facing the same way, and they
join into one screen up to 8 blocks wide and 6 high. Break one and the screen splits. Monitors glow, so
they're readable in the dark.

A monitor has the terminal's methods (`write`, `blit`, `clear`, `setCursorPos`, `setTextColour`,
`getSize` and the rest) plus:

| Method | |
| --- | --- |
| `setTextScale(scale)` | 0.5 to 5, in steps of 0.5. Smaller text fits more characters. |
| `getTextScale()` | |

The size in characters depends on the number of blocks and the text scale. Call `getSize()` after
changing either.

Right-clicking a monitor sends a `monitor_touch` event with the side and the character coordinates
touched. `monitor_resize` arrives when the screen is resized or its text scale changes.

To run any program with its output on a monitor:

```
> monitor right hello
```

Or redirect the terminal yourself:

```lua
local monitor = peripheral.find("monitor")
monitor.setTextScale(0.5)
local previous = term.redirect(monitor)
print("On the monitor")
term.redirect(previous)
```

Every player near a monitor sees the same screen.

## Disk drives and floppies

A disk drive holds one floppy disk. Right-click the drive to open it and put a floppy in its slot. Take
it out the same way, or have a computer eject it.

The floppy shows up as a folder: `disk` for the first drive, `disk2` for the second, and so on. Each
floppy has an ID and 125,000 bytes of storage. Its files live with the floppy, not the drive, so you can
carry programs between computers.

| Method | |
| --- | --- |
| `isDiskPresent()`, `hasData()` | |
| `getMountPath()` | `"disk"`, `"disk2"`... |
| `getDiskID()` | |
| `getDiskLabel()`, `setDiskLabel([label])` | The label shows as the item's name. |
| `ejectDisk()` | Pops the disk out of the drive as an item. |

The `disk` API calls the same methods by side: `disk.getLabel("left")`, `disk.eject("left")` and so on.
The `label` and `eject` programs work from the shell:

```
> label set left "Mining programs"
> eject left
```

A `disk` event arrives when a disk goes in and `disk_eject` when one comes out.

## Redstone

Every computer and turtle reads and emits redstone on all six sides.

```lua
redstone.setOutput("back", true)
redstone.setAnalogOutput("top", 7)
print(redstone.getInput("left"))
print(redstone.getAnalogInput("front"))
```

An output powers the block on that side, both strong and weak power, as in ComputerCraft. A `redstone` event arrives
whenever an input changes. A turtle's sides turn with it.

The `redstone` program (`rs`) does the same from the shell:

```
> redstone probe
> redstone set back true
> redstone pulse top 3 0.5
```
