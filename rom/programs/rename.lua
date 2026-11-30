-- rename <source> <destination>: rename a file or directory.
local args = { ... }
if #args < 2 then print("Usage: rename <source> <destination>") return end
local from, to = shell.resolve(args[1]), shell.resolve(args[2])
if not fs.exists(from) then printError("No matching files") return end
if fs.exists(to) then printError("Destination exists") return end
local ok, err = pcall(fs.move, from, to)
if not ok then printError(err) end
