-- gps locate | host [x y z]: find this computer, or serve its position to others.
local args = { ... }
if args[1] == "locate" then
  gps.locate(2, true)
elseif args[1] == "host" then
  local x, y, z = tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
  if not (x and y and z) then
    x, y, z = gps.locate(2, false)
    if not x then print("Usage: gps host <x> <y> <z>") return end
  end
  local side
  for _, s in ipairs(peripheral.getNames()) do
    if peripheral.getType(s) == "modem" then side = s break end
  end
  if not side then printError("No wireless modem attached") return end
  peripheral.call(side, "open", gps.CHANNEL_GPS)
  print("Serving GPS requests at " .. x .. ", " .. y .. ", " .. z)
  local served = 0
  while true do
    local _, s, ch, reply, msg = os.pullEvent("modem_message")
    if s == side and ch == gps.CHANNEL_GPS and msg == "PING" then
      peripheral.call(side, "transmit", reply, gps.CHANNEL_GPS, { x, y, z })
      served = served + 1
      local _, cy = term.getCursorPos()
      term.setCursorPos(1, cy)
      term.clearLine()
      write(served .. " GPS requests served")
    end
  end
else
  print("Usages:\ngps host <x> <y> <z>\ngps locate")
end
