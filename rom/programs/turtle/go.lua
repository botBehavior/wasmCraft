-- go <direction> [distance] ...: move the turtle. Directions: forward back up down left right.
local args = { ... }
if #args < 1 then print("Usage: go <direction> <distance>") return end
local moves = {
  fd = turtle.forward, forward = turtle.forward, forwards = turtle.forward,
  bk = turtle.back, back = turtle.back,
  up = turtle.up, dn = turtle.down, down = turtle.down,
  lt = turtle.turnLeft, left = turtle.turnLeft, rt = turtle.turnRight, right = turtle.turnRight,
}
local i = 1
while i <= #args do
  local move = moves[args[i]]
  if not move then printError("No such direction: " .. args[i]) return end
  local n = tonumber(args[i + 1])
  if n then i = i + 2 else n = 1; i = i + 1 end
  for _ = 1, n do
    if not move() then
      if turtle.getFuelLevel() == 0 then printError("Out of fuel") else printError("Movement obstructed") end
      return
    end
  end
end
