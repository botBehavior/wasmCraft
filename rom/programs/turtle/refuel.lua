-- refuel [count|all]: burn fuel from the inventory.
local args = { ... }
local limit = 1
if args[1] == "all" then limit = nil
elseif args[1] then limit = tonumber(args[1]) end
local burned = 0
for slot = 1, 16 do
  if limit and burned >= limit then break end
  if turtle.getItemCount(slot) > 0 then
    turtle.select(slot)
    if turtle.refuel(0) then
      local want = limit and math.min(limit - burned, turtle.getItemCount(slot)) or turtle.getItemCount(slot)
      local before = turtle.getItemCount(slot)
      turtle.refuel(want)
      burned = burned + (before - turtle.getItemCount(slot))
    end
  end
end
turtle.select(1)
print("Fuel level is " .. turtle.getFuelLevel())
if turtle.getFuelLevel() == turtle.getFuelLimit() then print("Fuel limit reached") end
