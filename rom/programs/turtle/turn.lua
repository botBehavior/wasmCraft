local args = { ... }
local n = tonumber(args[2]) or 1
local f = (args[1] == "right" or args[1] == "rt") and turtle.turnRight or turtle.turnLeft
for _ = 1, n do f() end
