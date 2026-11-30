-- fleet: a turtle's link to the dashboard. Load it with `local fleet = require("fleet")`.
--
-- fleet.report(job, status) finds the turtle with GPS and broadcasts what it's doing on the
-- "fleet" rednet protocol. fleet.count is the job's own tally (blocks dug, placed, logs cut).

local modem = peripheral.find("modem") or error("Equip a wireless modem first", 0)
rednet.open(peripheral.getName(modem))

local fleet = { count = 0 }

function fleet.report(job, status)
  local x, y, z = gps.locate(1)
  rednet.broadcast({
    name = os.getComputerLabel() or ("Turtle " .. os.getComputerID()),
    job = job,
    status = status,
    count = fleet.count,
    fuel = turtle.getFuelLevel(),
    fuelLimit = turtle.getFuelLimit(),
    x = x, y = y, z = z,
  }, "fleet")
end

-- Burn whatever fuel the turtle carries, keeping the selected slot.
function fleet.refuel()
  local selected = turtle.getSelectedSlot()
  for slot = 1, 16 do
    turtle.select(slot)
    turtle.refuel()
  end
  turtle.select(selected)
end

-- Select the first slot that holds something; false when the turtle is empty.
function fleet.selectAny()
  for slot = 1, 16 do
    if turtle.getItemCount(slot) > 0 then
      turtle.select(slot)
      return true
    end
  end
  return false
end

return fleet
