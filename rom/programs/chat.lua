-- chat <name>: talk to everyone in modem range over rednet. Type and press Enter; Ctrl+T to leave.
local name = ({ ... })[1] or ("Computer " .. os.getComputerID())
local side
for _, s in ipairs(peripheral.getNames()) do
  if peripheral.getType(s) == "modem" then side = s break end
end
if not side then printError("No modem attached") return end
rednet.open(side)
rednet.broadcast(name .. " joined", "chat")
print("Chatting as " .. name .. ". Ctrl+T to leave.")
parallel.waitForAny(function()
  while true do
    local _, msg = rednet.receive("chat")
    if term.isColour() then term.setTextColour(colors.lightBlue) end
    print(tostring(msg))
    term.setTextColour(colors.white)
  end
end, function()
  while true do
    local line = read()
    if line ~= "" then rednet.broadcast(name .. ": " .. line, "chat") end
  end
end)
