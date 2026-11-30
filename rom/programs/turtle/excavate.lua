-- excavate <diameter>: dig a square shaft down until it hits something it can't dig, then come back
-- up and drop what it mined into a chest behind its starting spot.
local args = { ... }
local size = tonumber(args[1])
if not size or size < 1 then print("Usage: excavate <diameter>") return end

-- Position relative to the start, as if the turtle starts facing +z; the shaft extends to +x and +z.
local x, y, z = 0, 0, 0
local dx, dz = 0, 1
local collected = 0

-- Minecraft's compass: north is -z, east +x. Facing south (+z), a right turn faces west (-x).
local function turn_left() turtle.turnLeft(); dx, dz = dz, -dx end
local function turn_right() turtle.turnRight(); dx, dz = -dz, dx end
local function face(tx, tz)
  while dx ~= tx or dz ~= tz do turn_right() end
end

local function free_slot()
  for s = 1, 16 do if turtle.getItemCount(s) == 0 then return true end end
  return false
end

local function refuel_to(needed)
  if turtle.getFuelLevel() >= needed then return true end
  for s = 1, 16 do
    turtle.select(s)
    while turtle.getFuelLevel() < needed and turtle.getItemCount(s) > 0 and turtle.refuel(1) do end
  end
  turtle.select(1)
  return turtle.getFuelLevel() >= needed
end

local function forward()
  local tries = 0
  while not turtle.forward() do
    if turtle.detect() then
      if not turtle.dig() then return false end
      collected = collected + 1
    elseif not turtle.attack() then
      tries = tries + 1
      if tries > 10 then return false end
      sleep(0.5)
    end
  end
  x, z = x + dx, z + dz
  return true
end

local function up()
  while not turtle.up() do
    if turtle.detectUp() then turtle.digUp() else sleep(0.5) end
  end
  y = y + 1
end

local function down()
  if turtle.detectDown() then
    if not turtle.digDown() then return false end
    collected = collected + 1
  end
  if not turtle.down() then return false end
  y = y - 1
  return true
end

-- Back to the layer's corner (x = 0, z = 0) at the current depth.
local function to_corner()
  if x > 0 then face(-1, 0) while x > 0 do forward() end end
  if z > 0 then face(0, -1) while z > 0 do forward() end end
  face(0, 1)
end

local function unload()
  face(0, -1)
  for s = 1, 16 do
    turtle.select(s)
    if turtle.getItemCount(s) > 0 and not turtle.refuel(0) then turtle.drop() end
  end
  turtle.select(1)
  face(0, 1)
end

local function surface_and_return(resume_y)
  to_corner()
  while y < 0 do up() end
  unload()
  while y > resume_y do down() end
end

local function dig_layer()
  for row = 0, size - 1 do
    face(0, row % 2 == 0 and 1 or -1)
    for _ = 1, size - 1 do
      if not forward() then return false end
      if not free_slot() then surface_and_return(y) end
    end
    if row < size - 1 then
      face(1, 0)
      if not forward() then return false end
    end
  end
  return true
end

if not refuel_to(size * size + 2) then
  print("Not enough fuel to start. Put fuel in my inventory.")
  return
end
print("Excavating...")
while true do
  if not dig_layer() then break end
  to_corner()
  if not refuel_to(size * size + 2 * size - y + 2) then
    print("Low on fuel, returning.")
    break
  end
  if not down() then break end
end
print("Returning to surface...")
to_corner()
while y < 0 do up() end
unload()
print("Mined " .. collected .. " items total.")
