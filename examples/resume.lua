-- resume <length>: dig a 1 x 2 tunnel that carries on where it left off after a restart.
--
-- A turtle's program stops when its chunk unloads or the server stops, and the turtle boots again
-- later. Run this from startup.lua so it starts again by itself:
--
--   shell.run("resume", 64)
--
-- It saves how far it has dug after every block. If the server stops in the middle of a move, the
-- turtle can't know whether that move finished, so the tunnel may come out one block long. A program
-- that must be exact can check its position with GPS when it starts.

local length = tonumber(({ ... })[1])
if not length then
  print("Usage: resume <length>")
  return
end

local progress = "/.resume"

local function load()
  for _, path in ipairs({ progress, progress .. ".new" }) do
    local file = fs.open(path, "r")
    if file then
      local done = tonumber(file.readAll())
      file.close()
      if done then return done end
    end
  end
  return 0
end

-- Write the new count beside the old one, then swap, so a restart never finds a half-written file.
local function save(done)
  local file = fs.open(progress .. ".new", "w")
  file.write(tostring(done))
  file.close()
  if fs.exists(progress) then fs.delete(progress) end
  fs.move(progress .. ".new", progress)
end

local function refuel()
  for slot = 1, 16 do
    turtle.select(slot)
    if turtle.refuel(0) then turtle.refuel() end
  end
  turtle.select(1)
  return turtle.getFuelLevel() > 0
end

local done = load()
if done >= length then
  print("The tunnel is finished. Delete /.resume to dig another.")
  return
end
print(("Digging from %d of %d"):format(done, length))

while done < length do
  if turtle.getFuelLevel() == 0 and not refuel() then
    printError("Out of fuel at " .. done .. ". Add fuel and reboot.")
    return
  end
  while turtle.detect() do
    turtle.dig()
  end
  if turtle.detectUp() then turtle.digUp() end
  if not turtle.forward() then
    printError("Blocked at " .. done .. ".")
    return
  end
  done = done + 1
  save(done)
end
print("Tunnel finished: " .. done .. " blocks.")
