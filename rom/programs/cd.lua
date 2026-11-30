-- cd <dir>: change the shell's directory.
local args = { ... }
if #args < 1 then
  print("Usage: cd <path>")
  return
end
local dir = shell.resolve(args[1])
if fs.isDir(dir) then shell.setDir(dir) else print("Not a directory") end
