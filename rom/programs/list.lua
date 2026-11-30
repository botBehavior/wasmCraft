-- list [dir]: the files in a directory; folders in green.
local args = { ... }
local dir = shell.resolve(args[1] or ".")
if not fs.isDir(dir) then
  printError("Not a directory")
  return
end
local files, dirs = {}, {}
for _, name in ipairs(fs.list(dir)) do
  if name:sub(1, 1) ~= "." then
    if fs.isDir(fs.combine(dir, name)) then dirs[#dirs + 1] = name else files[#files + 1] = name end
  end
end
table.sort(dirs)
table.sort(files)
if term.isColour() then
  textutils.tabulate(colors.green, dirs, colors.white, files)
else
  textutils.tabulate(dirs, files)
end
