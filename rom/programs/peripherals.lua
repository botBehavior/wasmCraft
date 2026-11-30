-- peripherals: everything attached to this computer.
local names = peripheral.getNames()
print("Attached Peripherals:")
if #names == 0 then print("None") return end
for _, n in ipairs(names) do print(n .. " (" .. tostring(peripheral.getType(n)) .. ")") end
