-- tunnel <length>: dig a tunnel 3 wide and 2 high forward, collecting what's mined.
local args = { ... }
local length = tonumber(args[1])
if not length or length < 1 then print("Usage: tunnel <length>") return end

local collected = 0
local function dig(f, detect)
  while detect() do
    if f() then collected = collected + 1 else return false end
    sleep(0.4) -- falling sand and gravel
  end
  return true
end
local function step()
  if turtle.getFuelLevel() == 0 then
    shell.run("refuel")
    if turtle.getFuelLevel() == 0 then printError("Out of fuel") return false end
  end
  if not dig(turtle.dig, turtle.detect) then return false end
  if not turtle.forward() then return false end
  dig(turtle.digUp, turtle.detectUp)
  turtle.turnLeft()
  dig(turtle.dig, turtle.detect)
  turtle.up()
  dig(turtle.dig, turtle.detect)
  turtle.turnRight()
  turtle.turnRight()
  dig(turtle.dig, turtle.detect)
  turtle.down()
  dig(turtle.dig, turtle.detect)
  turtle.turnLeft()
  return true
end

print("Tunnelling...")
for n = 1, length do
  if not step() then
    print("Stopped after " .. (n - 1) .. " blocks.")
    break
  end
end
print("Tunnel complete. Mined " .. collected .. " items.")
