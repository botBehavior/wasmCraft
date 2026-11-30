-- unequip <left|right>: take off what's on one side and put it in the inventory.
local args = { ... }
local side = args[1]
if side ~= "left" and side ~= "right" then print("Usage: unequip <left|right>") return end
local equipped = side == "left" and turtle.getEquippedLeft() or turtle.getEquippedRight()
if not equipped then print("Nothing to unequip") return end
local selected, free = turtle.getSelectedSlot(), nil
for slot = 1, 16 do
  if turtle.getItemCount(slot) == 0 then free = slot break end
end
if not free then printError("No space for the item") return end
turtle.select(free)
local ok, err
if side == "left" then ok, err = turtle.equipLeft() else ok, err = turtle.equipRight() end
turtle.select(selected)
if ok then print("Item stored in slot " .. free) else printError(err or "Could not unequip") end
