-- label get [drive] | set [drive] <text> | clear [drive]: this computer's label, or a disk's.
local args = { ... }
local cmd = table.remove(args, 1)
local drive
if args[1] and peripheral.getType(args[1]) == "drive" then drive = table.remove(args, 1) end
local function get()
  if drive then return peripheral.call(drive, "getDiskLabel") end
  return os.getComputerLabel()
end
local function set(l)
  if drive then peripheral.call(drive, "setDiskLabel", l) else os.setComputerLabel(l) end
end
local what = drive and "Disk" or "Computer"
if cmd == "get" or cmd == nil then
  local l = get()
  if l then print(what .. " label is \"" .. l .. "\"") else print("No " .. what:lower() .. " label") end
elseif cmd == "set" and args[1] then
  set(table.concat(args, " "))
  print(what .. " label set to \"" .. table.concat(args, " ") .. "\"")
elseif cmd == "clear" then
  set(nil)
  print(what .. " label cleared")
else
  print("Usages:\nlabel get [drive]\nlabel set [drive] <text>\nlabel clear [drive]")
end
