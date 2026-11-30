-- alias [name [program]]
local args = { ... }
if #args == 0 then
  local list = {}
  for k, v in pairs(shell.aliases()) do list[#list + 1] = k .. ":" .. v end
  table.sort(list)
  textutils.tabulate(list)
elseif #args == 1 then
  shell.clearAlias(args[1])
else
  shell.setAlias(args[1], args[2])
end
