-- repeat: pass rednet messages on through every modem on this computer, so computers beyond each
-- other's range (or on different networks) can still reach each other. Runs until terminated.
local modems = {}
for _, side in ipairs(peripheral.getNames()) do
  if peripheral.getType(side) == "modem" then
    rednet.open(side)
    peripheral.call(side, "open", rednet.CHANNEL_REPEAT)
    modems[#modems + 1] = side
  end
end
if #modems == 0 then
  printError("No modems found.")
  return
end
print(#modems == 1 and "1 modem found." or #modems .. " modems found.")

local seen, repeated = {}, 0
local ok, err = pcall(function()
  while true do
    local _, _, channel, reply, msg = os.pullEvent("modem_message")
    if channel == rednet.CHANNEL_REPEAT and type(msg) == "table" and type(msg.nMessageID) == "number"
      and type(msg.nRecipient) == "number" and not seen[msg.nMessageID] then
      local now = os.clock()
      seen[msg.nMessageID] = now + 30
      local to = msg.nRecipient
      if to ~= rednet.CHANNEL_BROADCAST then to = to % rednet.MAX_ID_CHANNELS end
      for _, side in ipairs(modems) do
        peripheral.call(side, "transmit", to, reply, msg)
        peripheral.call(side, "transmit", rednet.CHANNEL_REPEAT, reply, msg)
      end
      repeated = repeated + 1
      local _, y = term.getCursorPos()
      term.setCursorPos(1, y)
      term.clearLine()
      write(repeated == 1 and "1 message repeated." or repeated .. " messages repeated.")
      for id, expires in pairs(seen) do
        if expires < now then seen[id] = nil end
      end
    end
  end
end)
for _, side in ipairs(modems) do
  if peripheral.getType(side) == "modem" then peripheral.call(side, "close", rednet.CHANNEL_REPEAT) end
end
print()
if not ok and err ~= "Terminated" then printError(err) end
