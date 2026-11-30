-- tower <height>: build a hollow 3 x 3 tower from the blocks in the inventory, reporting to the
-- dashboard. The tower rises in front of the turtle and to its right.

local fleet = require("fleet")
local height = tonumber(({ ... })[1]) or 12

fleet.refuel()
turtle.up()
turtle.forward()
for level = 1, height do
  for _ = 1, 4 do
    for _ = 1, 2 do
      if not fleet.selectAny() then
        fleet.report("Builder", "Out of blocks")
        return
      end
      if turtle.placeDown() then fleet.count = fleet.count + 1 end
      fleet.report("Builder", "Level " .. level .. " of " .. height)
      turtle.forward()
    end
    turtle.turnRight()
  end
  turtle.up()
end
fleet.report("Builder", "Done")
