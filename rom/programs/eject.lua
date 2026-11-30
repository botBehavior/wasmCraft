-- eject <side>: take the disk out of the drive on that side.
local args = { ... }
if #args < 1 then print("Usage: eject <drive>") return end
if peripheral.getType(args[1]) ~= "drive" then printError("No disk drive on " .. args[1]) return end
if not peripheral.call(args[1], "isDiskPresent") then print("No disk in drive") return end
peripheral.call(args[1], "ejectDisk")
