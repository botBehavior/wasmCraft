-- dance: a short dance. Hold Ctrl+T to stop.
print("Preparing to get down.")
local moves = {
  turtle.turnLeft, turtle.turnRight, turtle.turnRight, turtle.turnLeft,
  turtle.up, turtle.down, turtle.turnLeft, turtle.turnLeft,
}
for round = 1, 3 do
  for _, move in ipairs(moves) do
    move()
    sleep(0.25)
  end
end
print("Phew.")
