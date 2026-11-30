-- delete <paths...>: delete files and directories (wildcards allowed).
local args = { ... }
if #args < 1 then print("Usage: rm <paths>") return end
for _, a in ipairs(args) do
  local matches = fs.find(shell.resolve(a))
  if #matches == 0 then printError(a .. ": No matching files") end
  for _, p in ipairs(matches) do
    if fs.isReadOnly(p) then printError("Cannot delete read-only file /" .. p)
    else fs.delete(p) end
  end
end
