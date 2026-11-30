-- move <source> <destination>
local args = { ... }
if #args < 2 then print("Usage: mv <source> <destination>") return end
local from, to = shell.resolve(args[1]), shell.resolve(args[2])
local matches = fs.find(from)
if #matches == 0 then printError("No matching files") return end
for _, src in ipairs(matches) do
  local dst = to
  if fs.isDir(to) then dst = fs.combine(to, fs.getName(src)) end
  local ok, err = pcall(fs.move, src, dst)
  if not ok then printError(err) end
end
