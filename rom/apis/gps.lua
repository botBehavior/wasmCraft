-- gps: find this computer's position from gps hosts within modem range (at least three, four to be sure).
CHANNEL_GPS = 65534

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function add(a, b) return { a[1] + b[1], a[2] + b[2], a[3] + b[3] } end
local function mul(a, s) return { a[1] * s, a[2] * s, a[3] * s } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function len(a) return math.sqrt(dot(a, a)) end
local function norm(a) local l = len(a) return mul(a, 1 / l) end
local function round(a) return { math.floor(a[1] + 0.5), math.floor(a[2] + 0.5), math.floor(a[3] + 0.5) } end

-- The one or two points at distances d1..d3 from p1..p3.
local function trilaterate(f1, f2, f3)
  local p1, p2, p3 = f1.pos, f2.pos, f3.pos
  local d = len(sub(p2, p1))
  if d == 0 then return nil end
  local ex = norm(sub(p2, p1))
  local i = dot(ex, sub(p3, p1))
  local eyv = sub(sub(p3, p1), mul(ex, i))
  if len(eyv) < 1e-6 then return nil end
  local ey = norm(eyv)
  local ez = cross(ex, ey)
  local j = dot(ey, sub(p3, p1))
  local x = (f1.d ^ 2 - f2.d ^ 2 + d ^ 2) / (2 * d)
  local y = (f1.d ^ 2 - f3.d ^ 2 + i ^ 2 + j ^ 2) / (2 * j) - (i / j) * x
  local z2 = f1.d ^ 2 - x ^ 2 - y ^ 2
  local base = add(p1, add(mul(ex, x), mul(ey, y)))
  if z2 < 0.01 then return round(base) end
  local z = math.sqrt(math.max(z2, 0))
  return round(add(base, mul(ez, z))), round(sub(base, mul(ez, z)))
end

function locate(timeout, debug)
  timeout = timeout or 2
  local side
  for _, s in ipairs(peripheral.getNames()) do
    if peripheral.getType(s) == "modem" then side = s break end
  end
  if not side then
    if debug then print("No wireless modem attached") end
    return nil
  end
  if debug then print("Finding position...") end
  local was_open = peripheral.call(side, "isOpen", CHANNEL_GPS)
  if not was_open then peripheral.call(side, "open", CHANNEL_GPS) end
  peripheral.call(side, "transmit", CHANNEL_GPS, CHANNEL_GPS, "PING")
  local fixes = {}
  local timer = os.startTimer(timeout)
  while true do
    local e, a, ch, _, msg, dist = os.pullEvent()
    if e == "modem_message" and a == side and ch == CHANNEL_GPS and type(msg) == "table" and #msg == 3 and dist then
      fixes[#fixes + 1] = { pos = { msg[1], msg[2], msg[3] }, d = dist }
      if debug then print(dist .. " metres from " .. msg[1] .. ", " .. msg[2] .. ", " .. msg[3]) end
      if #fixes >= 4 then break end
    elseif e == "timer" and a == timer then
      break
    end
  end
  if not was_open then peripheral.call(side, "close", CHANNEL_GPS) end
  if #fixes < 3 then
    if debug then print("Could not determine position") end
    return nil
  end
  local a, b = trilaterate(fixes[1], fixes[2], fixes[3])
  local pos = a
  if b then
    pos = nil
    if fixes[4] then
      local function fits(p) return math.abs(len(sub(p, fixes[4].pos)) - fixes[4].d) < 0.5 end
      if fits(a) and not fits(b) then pos = a elseif fits(b) and not fits(a) then pos = b end
    end
  end
  if not pos then
    if debug then print("Ambiguous position") end
    return nil
  end
  if debug then print("Position is " .. pos[1] .. ", " .. pos[2] .. ", " .. pos[3]) end
  return pos[1], pos[2], pos[3]
end
