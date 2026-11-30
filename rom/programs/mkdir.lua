-- mkdir <dirs...>: make directories.
local args = { ... }
if #args < 1 then print("Usage: mkdir <paths>") return end
for _, a in ipairs(args) do
  local p = shell.resolve(a)
  if fs.exists(p) and not fs.isDir(p) then printError(a .. ": Destination exists")
  elseif fs.isReadOnly(p) then printError(a .. ": Access denied")
  else fs.makeDir(p) end
end
