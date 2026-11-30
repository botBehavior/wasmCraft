-- apis: the APIs loaded on this computer.
local names = {}
for name, value in pairs(_G) do
  if type(value) == "table" and name ~= "_G" and name ~= "package" then names[#names + 1] = name end
end
table.sort(names)
print("APIs loaded:")
textutils.tabulate(names)
