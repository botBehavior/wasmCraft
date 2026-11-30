-- lumberjack <length>: walk a row of trees, cutting each trunk to the top, reporting to the
-- dashboard. Needs a turtle with an axe (or any digging tool) equipped.

local fleet = require("fleet")
local length = tonumber(({ ... })[1]) or 16

local function isLog(ok, block)
  return ok and block.name:find("_log$") ~= nil
end

local function fell()
  fleet.report("Lumberjack", "Felling")
  turtle.dig()
  turtle.forward()
  fleet.count = fleet.count + 1
  local climbed = 0
  while isLog(turtle.inspectUp()) do
    turtle.digUp()
    turtle.up()
    climbed = climbed + 1
    fleet.count = fleet.count + 1
  end
  for _ = 1, climbed do turtle.down() end
end

fleet.refuel()
for step = 1, length do
  if isLog(turtle.inspect()) then
    fell()
  else
    turtle.dig()
    turtle.forward()
  end
  fleet.report("Lumberjack", "Walking the row, " .. step .. " of " .. length)
end
fleet.report("Lumberjack", "Done")
