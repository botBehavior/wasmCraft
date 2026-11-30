-- craft [count|all]: craft with the items in the turtle's inventory, using an equipped crafting table.
local args = { ... }
local limit = 1
if args[1] == "all" then limit = 64
elseif args[1] then
  limit = tonumber(args[1])
  if not limit then print("Usage: craft [count|all]") return end
end
local function total()
  local n = 0
  for slot = 1, 16 do n = n + turtle.getItemCount(slot) end
  return n
end
local before = total()
local ok, err = turtle.craft(limit)
if not ok then printError(err or "No crafting recipe") return end
local made = total() - before
print(made > 0 and ("Crafted " .. made .. " item" .. (made == 1 and "" or "s")) or "Crafted")
