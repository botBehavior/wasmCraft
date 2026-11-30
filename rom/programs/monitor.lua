-- monitor <side> <program> [args]: run a program with its output on a monitor.
local args = { ... }
if #args < 2 then
  print("Usage: monitor <side> <program> <arguments>")
  return
end
local side = args[1]
if peripheral.getType(side) ~= "monitor" then
  printError("No monitor on side " .. side)
  return
end
local mon = peripheral.wrap(side)
local old = term.redirect(mon)
local ok, err = pcall(function()
  -- Touching the monitor works like a click on it.
  shell.run(table.concat(args, " ", 2))
end)
term.redirect(old)
if not ok then printError(err) end
