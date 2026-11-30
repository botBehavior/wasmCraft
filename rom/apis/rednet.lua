-- rednet: messages between computers, addressed by computer ID, over modems.
-- Each message goes out on the recipient's ID as its channel (or the broadcast channel) in a table
-- that carries a random message ID, so repeats are dropped, and an optional protocol name.

CHANNEL_BROADCAST = 65535
CHANNEL_REPEAT = 65533
MAX_ID_CHANNELS = 65500

local seen = {}
local hosting = {}

local function modems()
  local out = {}
  for _, side in ipairs(peripheral.getNames()) do
    if peripheral.getType(side) == "modem" then out[#out + 1] = side end
  end
  return out
end

local function id_channel(id) return id % MAX_ID_CHANNELS end

function open(side)
  if type(side) ~= "string" then error("bad argument #1 (string expected)", 2) end
  if peripheral.getType(side) ~= "modem" then error("No such modem: " .. side, 2) end
  peripheral.call(side, "open", id_channel(os.getComputerID()))
  peripheral.call(side, "open", CHANNEL_BROADCAST)
end

function close(side)
  local sides = side and { side } or modems()
  for _, s in ipairs(sides) do
    if peripheral.getType(s) == "modem" then
      peripheral.call(s, "close", id_channel(os.getComputerID()))
      peripheral.call(s, "close", CHANNEL_BROADCAST)
    end
  end
end

function isOpen(side)
  local sides = side and { side } or modems()
  for _, s in ipairs(sides) do
    if peripheral.getType(s) == "modem" and peripheral.call(s, "isOpen", id_channel(os.getComputerID()))
      and peripheral.call(s, "isOpen", CHANNEL_BROADCAST) then
      return true
    end
  end
  return false
end

function send(recipient, message, protocol)
  if type(recipient) ~= "number" then error("bad argument #1 (number expected)", 2) end
  local id = math.random(1, 2147483647)
  seen[id] = os.clock() + 30
  local envelope = { nMessageID = id, nRecipient = recipient, nSender = os.getComputerID(), message = message, sProtocol = protocol }
  if recipient == os.getComputerID() then
    os.queueEvent("rednet_message", os.getComputerID(), message, protocol)
    return true
  end
  local sent = false
  local channel = recipient == CHANNEL_BROADCAST and CHANNEL_BROADCAST or id_channel(recipient)
  -- A copy on the repeat channel lets repeaters carry it beyond this modem's range.
  for _, side in ipairs(modems()) do
    if isOpen(side) then
      peripheral.call(side, "transmit", channel, id_channel(os.getComputerID()), envelope)
      peripheral.call(side, "transmit", CHANNEL_REPEAT, id_channel(os.getComputerID()), envelope)
      sent = true
    end
  end
  return sent
end

function broadcast(message, protocol)
  send(CHANNEL_BROADCAST, message, protocol)
end

function receive(protocol_filter, timeout)
  if type(protocol_filter) == "number" and timeout == nil then
    protocol_filter, timeout = nil, protocol_filter
  end
  local timer = timeout and os.startTimer(timeout)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "rednet_message" and (protocol_filter == nil or c == protocol_filter) then
      return a, b, c
    elseif event == "timer" and a == timer then
      return nil
    end
  end
end

function host(protocol, hostname)
  if type(protocol) ~= "string" or type(hostname) ~= "string" then error("expected protocol and hostname", 2) end
  if hostname == "localhost" then error("Reserved hostname", 2) end
  hosting[protocol] = hostname
end

function unhost(protocol) hosting[protocol] = nil end

function lookup(protocol, hostname)
  local results = {}
  if hosting[protocol] and (hostname == nil or hosting[protocol] == hostname) then
    if hostname then return os.getComputerID() end
    results[1] = os.getComputerID()
  end
  if not isOpen() then return hostname and nil or unpack(results) end
  broadcast({ sType = "lookup", sProtocol = protocol, sHostname = hostname }, "dns")
  local timer = os.startTimer(2)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "rednet_message" and c == "dns" and type(b) == "table" and b.sType == "lookup response"
      and b.sProtocol == protocol then
      if hostname == nil then
        results[#results + 1] = a
      elseif b.sHostname == hostname then
        return a
      end
    elseif event == "timer" and a == timer then
      break
    end
  end
  if hostname then return nil end
  return unpack(results)
end

-- Runs beside the shell: turns modem messages for this computer into rednet_message events, and
-- answers lookups for the protocols it hosts.
function run()
  while true do
    local _, _, channel, reply, msg = os.pullEventRaw("modem_message")
    local me = os.getComputerID()
    if (channel == id_channel(me) or channel == CHANNEL_BROADCAST) and type(msg) == "table"
      and type(msg.nMessageID) == "number" and not seen[msg.nMessageID]
      and (msg.nRecipient == me or msg.nRecipient == CHANNEL_BROADCAST) then
      seen[msg.nMessageID] = os.clock() + 30
      local sender = msg.nSender or reply
      if msg.sProtocol == "dns" and type(msg.message) == "table" and msg.message.sType == "lookup" then
        local name = hosting[msg.message.sProtocol]
        if name and (msg.message.sHostname == nil or msg.message.sHostname == name) then
          send(sender, { sType = "lookup response", sProtocol = msg.message.sProtocol, sHostname = name }, "dns")
        end
      else
        os.queueEvent("rednet_message", sender, msg.message, msg.sProtocol)
      end
      for id, expires in pairs(seen) do
        if expires < os.clock() then seen[id] = nil end
      end
    end
  end
end
