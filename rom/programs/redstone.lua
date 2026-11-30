-- redstone probe | set <side> <true/false/0-15> | pulse <side> <count> <period>
local args = { ... }
local cmd = args[1]
if cmd == "probe" or cmd == nil then
  local on = {}
  for _, side in ipairs(redstone.getSides()) do
    local level = redstone.getAnalogInput(side)
    if level > 0 then on[#on + 1] = side .. " (" .. level .. ")" end
  end
  print("Redstone inputs: " .. (#on > 0 and table.concat(on, ", ") or "None"))
elseif cmd == "set" and args[2] and args[3] then
  local v = args[3]
  if v == "true" or v == "false" then redstone.setOutput(args[2], v == "true")
  else redstone.setAnalogOutput(args[2], tonumber(v) or 0) end
elseif cmd == "pulse" and args[2] then
  local count, period = tonumber(args[3]) or 1, tonumber(args[4]) or 0.5
  for _ = 1, count do
    redstone.setOutput(args[2], true)
    sleep(period / 2)
    redstone.setOutput(args[2], false)
    sleep(period / 2)
  end
else
  print("Usages:\nredstone probe\nredstone set <side> <value>\nredstone pulse <side> <count> <period>")
end
