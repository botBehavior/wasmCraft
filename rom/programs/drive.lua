-- drive [path]: which drive a path is on, and how much space it has left.
local args = { ... }
local path = shell.resolve(args[1] or "")
if not fs.exists(path) then printError("No such path") return end
local free = fs.getFreeSpace(path)
local text
if free == "unlimited" or free == math.huge then text = "unlimited"
elseif free >= 1024 * 1024 then text = string.format("%.1fMB", free / 1024 / 1024)
elseif free >= 1024 then text = string.format("%dKB", math.floor(free / 1024))
else text = free .. "B" end
print(fs.getDrive(path) .. " (" .. text .. " remaining)")
