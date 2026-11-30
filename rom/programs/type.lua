-- type <path>: print a file (alias cat).
local args = { ... }
if #args < 1 then print("Usage: type <path>") return end
local p = shell.resolve(args[1])
if not fs.exists(p) or fs.isDir(p) then printError("No such file") return end
local h = fs.open(p, "r")
print(h.readAll())
h.close()
