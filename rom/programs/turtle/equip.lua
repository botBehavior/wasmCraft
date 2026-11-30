-- equip <slot> <left|right>: equip the item in a slot (a tool, modem or crafting table) on one side.
local args = { ... }
local slot, side = tonumber(args[1]), args[2]
if not slot or (side ~= "left" and side ~= "right") then print("Usage: equip <slot> <left|right>") return end
if turtle.getItemCount(slot) == 0 then print("Nothing to equip") return end
local selected = turtle.getSelectedSlot()
turtle.select(slot)
local ok, err
if side == "left" then ok, err = turtle.equipLeft() else ok, err = turtle.equipRight() end
turtle.select(selected)
if ok then
  print("Item equipped")
  if turtle.getItemCount(slot) > 0 then print("Previous item stored in slot " .. slot) end
else
  printError(err or "Item not equippable")
end
