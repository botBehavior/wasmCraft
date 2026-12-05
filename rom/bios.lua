-- wasmCraft OS: the bios. Builds every API on the machine's two-function bridge, then starts the shell.
-- Lua 5.1. The machine passes values in a small text format (see mod/src/abi.rs):
--   _ nil, T/F booleans, n<number>; numbers, s<len>:<bytes> strings, { key value ... } tables.

local wc_call = __wc_call
_G.__wc_call = nil

local floor, huge, format, concat = math.floor, math.huge, string.format, table.concat

-- Lua 5.1 can't yield across pcall, but CC programs do it everywhere (os.run -> pcall -> os.pullEvent).
-- These run the function in a coroutine and pass its yields through to whoever resumed us, so a yield
-- inside a protected call reaches the event loop (or a user's own coroutine) as if pcall weren't there.
local native_pcall, co_create, co_resume, co_yield, co_status =
  pcall, coroutine.create, coroutine.resume, coroutine.yield, coroutine.status
local function pack(...) return { n = select("#", ...), ... } end

local function yield_pcall(handler, f, ...)
  if type(f) ~= "function" then
    local mt = getmetatable(f)
    if not (mt and mt.__call) then
      return false, "attempt to call a " .. type(f) .. " value"
    end
  end
  local co = co_create(function(...) return f(...) end)
  local args = pack(...)
  while true do
    local res = pack(co_resume(co, unpack(args, 1, args.n)))
    if not res[1] then
      if handler then return false, handler(res[2]) end
      return false, res[2]
    end
    if co_status(co) == "dead" then return true, unpack(res, 2, res.n) end
    args = pack(co_yield(unpack(res, 2, res.n)))
  end
end
function pcall(f, ...) return yield_pcall(nil, f, ...) end
function xpcall(f, handler, ...) return yield_pcall(handler, f, ...) end

-- Lua 5.2 library behaviour that CC programs rely on, on top of the 5.1 interpreter. (Syntax such as
-- goto and \x escapes needs the interpreter itself.)
table.unpack = unpack
table.pack = pack

local native_load, native_loadstring, native_setfenv = load, loadstring, setfenv
function load(chunk, name, mode, env)
  local fn, err
  if type(chunk) == "string" then
    local binary = chunk:byte(1) == 27
    if mode == "t" and binary then return nil, "attempt to load a binary chunk (mode is 't')" end
    if mode == "b" and not binary then return nil, "attempt to load a text chunk (mode is 'b')" end
    fn, err = native_loadstring(chunk, name)
  elseif type(chunk) == "function" then
    fn, err = native_load(chunk, name)
  else
    error("bad argument #1 to 'load' (string or function expected, got " .. type(chunk) .. ")", 2)
  end
  if fn and env ~= nil then native_setfenv(fn, env) end
  return fn, err
end

function rawlen(v)
  local t = type(v)
  if t ~= "table" and t ~= "string" then error("table or string expected", 2) end
  return #v
end

local native_rep = string.rep
function string.rep(s, n, sep)
  if sep == nil or sep == "" or n <= 1 then return native_rep(s, n) end
  return native_rep(s .. sep, n - 1) .. s
end

local native_log, log10 = math.log, math.log10
function math.log(x, base)
  if base == nil then return native_log(x) end
  if base == 10 then return log10(x) end
  return native_log(x) / native_log(base)
end

local function encode(v, out, depth)
  local t = type(v)
  if v == nil then
    out[#out + 1] = "_"
  elseif t == "boolean" then
    out[#out + 1] = v and "T" or "F"
  elseif t == "number" then
    local s
    if v ~= v then s = "nan"
    elseif v == huge then s = "inf"
    elseif v == -huge then s = "-inf"
    elseif v == floor(v) and v > -1e15 and v < 1e15 then s = format("%d", v)
    else s = format("%.17g", v) end
    out[#out + 1] = "n" .. s .. ";"
  elseif t == "string" then
    out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "table" then
    if depth > 64 then error("Cannot pass a table nested this deeply", 0) end
    out[#out + 1] = "{"
    for k, val in pairs(v) do
      local kt = type(k)
      if kt ~= "function" and kt ~= "thread" and kt ~= "userdata" then
        encode(k, out, depth + 1)
        encode(val, out, depth + 1)
      end
    end
    out[#out + 1] = "}"
  else
    out[#out + 1] = "_" -- functions, threads and userdata don't cross; CC passes them as nil
  end
end

local function decode(s, i)
  local c = s:sub(i, i)
  if c == "_" then return nil, i + 1
  elseif c == "T" then return true, i + 1
  elseif c == "F" then return false, i + 1
  elseif c == "n" then
    local j = s:find(";", i, true)
    local txt = s:sub(i + 1, j - 1)
    local n
    if txt == "nan" or txt == "-nan" then n = 0 / 0
    elseif txt == "inf" then n = huge
    elseif txt == "-inf" then n = -huge
    else n = tonumber(txt) end
    return n, j + 1
  elseif c == "s" then
    local j = s:find(":", i, true)
    local len = tonumber(s:sub(i + 1, j - 1))
    return s:sub(j + 1, j + len), j + len + 1
  elseif c == "{" then
    local t = {}
    i = i + 1
    while s:sub(i, i) ~= "}" do
      local k, v
      k, i = decode(s, i)
      v, i = decode(s, i)
      if k ~= nil then t[k] = v end
    end
    return t, i + 1
  end
  error("bad value from the machine at byte " .. i, 0)
end

-- Every value in s from byte i, as a list with its length in n (values may be nil).
local function decode_all(s, i)
  local out, n = {}, 0
  while i <= #s do
    n = n + 1
    out[n], i = decode(s, i)
  end
  out.n = n
  return out
end

-- Call a method on one of the machine's devices. Raises the device's error at the API's caller.
-- A call into the world (a turtle move, a peripheral) answers "P<task id>" at once; its result comes
-- later as a task_complete event, which we wait for by yielding, so other coroutines keep running.
local function native(device, method, ...)
  local out = {}
  for i = 1, select("#", ...) do encode((select(i, ...)), out, 0) end
  local reply = wc_call(device, method, concat(out))
  local kind = reply:sub(1, 1)
  if kind == "E" then error(reply:sub(2), 3) end
  if kind == "P" then
    local id = tonumber(reply:sub(2))
    while true do
      local e = { coroutine.yield("task_complete") }
      if e[1] == "task_complete" and e[2] == id then
        if e[3] then return unpack(e, 4, table.maxn(e)) end
        error(e[4], 3)
      end
    end
  end
  local r = decode_all(reply, 2)
  return unpack(r, 1, r.n)
end

local function expect(n, v, ...)
  local t = type(v)
  for i = 1, select("#", ...) do
    if t == select(i, ...) then return v end
  end
  local names = concat({ ... }, " or ")
  error(format("bad argument #%d (%s expected, got %s)", n, names, t), 3)
end

-- colors ------------------------------------------------------------------------------------------

colors = {
  white = 1, orange = 2, magenta = 4, lightBlue = 8, yellow = 16, lime = 32, pink = 64, gray = 128,
  lightGray = 256, cyan = 512, purple = 1024, blue = 2048, brown = 4096, green = 8192, red = 16384,
  black = 32768,
}
local function has_bit(set, bit) return floor(set / bit) % 2 == 1 end
function colors.combine(...)
  local r = 0
  for i = 1, select("#", ...) do
    local c = select("#", ...) > 0 and select(i, ...) or 0
    for b = 0, 15 do
      local bit = 2 ^ b
      if has_bit(c, bit) and not has_bit(r, bit) then r = r + bit end
    end
  end
  return r
end
function colors.subtract(set, ...)
  local r = set
  for i = 1, select("#", ...) do
    local c = select(i, ...)
    for b = 0, 15 do
      local bit = 2 ^ b
      if has_bit(c, bit) and has_bit(r, bit) then r = r - bit end
    end
  end
  return r
end
function colors.test(set, c) return has_bit(set, c) end
function colors.toBlit(c)
  for b = 0, 15 do
    if c == 2 ^ b then return ("0123456789abcdef"):sub(b + 1, b + 1) end
  end
  error("Invalid colour", 2)
end
function colors.fromBlit(ch)
  local i = ("0123456789abcdef"):find(ch:lower(), 1, true)
  return i and 2 ^ (i - 1) or nil
end
function colors.packRGB(r, g, b)
  expect(1, r, "number"); expect(2, g, "number"); expect(3, b, "number")
  local function byte(v) return floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
  return byte(r) * 65536 + byte(g) * 256 + byte(b)
end
function colors.unpackRGB(rgb)
  expect(1, rgb, "number")
  return floor(rgb / 65536) % 256 / 255, floor(rgb / 256) % 256 / 255, floor(rgb) % 256 / 255
end
function colors.rgb8(r, g, b)
  if g == nil and b == nil then return colors.unpackRGB(r) end
  return colors.packRGB(r, g, b)
end
colours = {}
for k, v in pairs(colors) do colours[k] = v end
colours.grey, colours.lightGrey = colors.gray, colors.lightGray
colours.gray, colours.lightGray = nil, nil

-- term --------------------------------------------------------------------------------------------

local term_methods = {
  "write", "blit", "clear", "clearLine", "scroll", "getCursorPos", "setCursorPos", "getCursorBlink",
  "setCursorBlink", "getSize", "isColour", "isColor", "getTextColour", "getTextColor", "setTextColour",
  "setTextColor", "getBackgroundColour", "getBackgroundColor", "setBackgroundColour",
  "setBackgroundColor", "getPaletteColour", "getPaletteColor", "setPaletteColour", "setPaletteColor",
  "getLine",
}
local native_term = {}
for _, m in ipairs(term_methods) do
  native_term[m] = function(...) return native("term", m, ...) end
end
local current = native_term
term = {}
for _, m in ipairs(term_methods) do
  term[m] = function(...) return current[m](...) end
end
-- The palette as the computer booted, before any program changed it.
local native_palette = {}
for i = 0, 15 do native_palette[2 ^ i] = { native_term.getPaletteColour(2 ^ i) } end
function term.nativePaletteColour(c)
  local p = native_palette[c]
  if not p then error("Invalid colour (got " .. tostring(c) .. ")", 2) end
  return p[1], p[2], p[3]
end
term.nativePaletteColor = term.nativePaletteColour
function term.native() return native_term end
function term.current() return current end
function term.redirect(target)
  expect(1, target, "table")
  local old = current
  current = target
  return old
end

-- display: an image shown in place of the text ---------------------------------------------------
-- present(width, height, pixels [, options]): pixels row by row, four bytes (RGBA) each, or one byte
-- each indexing options.palette (a string of RGB triples, up to 256 colours). options.aspect is how
-- wide the image shows per unit of height (4/3 for a 320 x 200 frame meant for a 4:3 screen). Up to
-- 1024 pixels a side and 1 MiB of pixels. The image stays until clear(), or the program ends.

display = {}
function display.present(width, height, pixels, options)
  expect(1, width, "number")
  expect(2, height, "number")
  expect(3, pixels, "string")
  if options ~= nil then expect(4, options, "table") end
  native("display", "present", width, height, pixels, options)
end
function display.clear() native("display", "clear") end

-- keys (GLFW key codes, as CC uses) ---------------------------------------------------------------

keys = {
  space = 32, apostrophe = 39, comma = 44, minus = 45, period = 46, slash = 47, semicolon = 59,
  equals = 61, leftBracket = 91, backslash = 92, rightBracket = 93, grave = 96,
  enter = 257, tab = 258, backspace = 259, insert = 260, delete = 261, right = 262, left = 263,
  down = 264, up = 265, pageUp = 266, pageDown = 267, home = 268, ["end"] = 269, capsLock = 280,
  scrollLock = 281, numLock = 282, printScreen = 283, pause = 284, escape = 256,
  leftShift = 340, leftCtrl = 341, leftAlt = 342, leftSuper = 343, rightShift = 344, rightCtrl = 345,
  rightAlt = 346, menu = 348,
}
local digits = { "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" }
for i = 0, 9 do keys[digits[i + 1]] = 48 + i end
for i = 0, 25 do keys[string.char(97 + i)] = 65 + i end
for i = 1, 25 do keys["f" .. i] = 289 + i end
for i = 0, 9 do keys["numPad" .. i] = 320 + i end
keys.numPadEnter = 335
local key_names = {}
for k, v in pairs(keys) do key_names[v] = k end
function keys.getName(code) return key_names[code] end

-- os ----------------------------------------------------------------------------------------------

os = {}

function os.pullEventRaw(filter) return coroutine.yield(filter) end
function os.pullEvent(filter)
  local e = { coroutine.yield(filter) }
  if e[1] == "terminate" then error("Terminated", 0) end
  return unpack(e, 1, table.maxn(e))
end
function os.getComputerID() return native("os", "getComputerID") end
os.computerID = os.getComputerID
function os.getComputerLabel() return native("os", "getComputerLabel") end
os.computerLabel = os.getComputerLabel
function os.setComputerLabel(label)
  if label ~= nil then expect(1, label, "string") end
  native("os", "setComputerLabel", label)
end
function os.clock() return native("os", "clock") end
function os.startTimer(t) return native("os", "startTimer", expect(1, t, "number")) end
function os.cancelTimer(id) native("os", "cancelTimer", expect(1, id, "number")) end
function os.queueEvent(name, ...) native("os", "queueEvent", expect(1, name, "string"), ...) end
function os.shutdown() native("os", "shutdown") end
function os.reboot() native("os", "reboot") end
-- Clocks. "ingame" is the world's day/night cycle (hours 0-24, days from 1); "utc" and "local" are
-- the real clock. A computer with no world (a test rig) counts in-game time from its own uptime.
local function ingame_time()
  return native("os", "getTime") or (os.clock() / 50 + 6) % 24
end
local function ingame_day()
  return native("os", "getDay") or floor((os.clock() / 50 + 6) / 24) + 1
end
local function clock_kind(kind)
  if kind == nil then return "ingame" end
  if kind ~= "ingame" and kind ~= "utc" and kind ~= "local" then error("Unsupported operation", 3) end
  return kind
end

-- Days since 1970-01-01 to a civil date and back (proleptic Gregorian).
local function civil_from_days(days)
  days = days + 719468
  local era = floor(days / 146097)
  local doe = days - era * 146097
  local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
  local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
  local mp = floor((5 * doy + 2) / 153)
  local d = doy - floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  local y = yoe + era * 400 + (m <= 2 and 1 or 0)
  return y, m, d
end
local function days_from_civil(y, m, d)
  y = y + floor((m - 1) / 12)
  m = (m - 1) % 12 + 1
  if m <= 2 then y = y - 1 end
  local era = floor(y / 400)
  local yoe = y - era * 400
  local mp = m > 2 and m - 3 or m + 9
  local doy = floor((153 * mp + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy - 719468
end

local function date_table(t)
  local days = floor(t / 86400)
  local secs = t - days * 86400
  local y, m, d = civil_from_days(days)
  return {
    year = y, month = m, day = d,
    hour = floor(secs / 3600), min = floor(secs / 60) % 60, sec = floor(secs % 60),
    wday = (days + 4) % 7 + 1, yday = days - days_from_civil(y, 1, 1) + 1, isdst = false,
  }
end

function os.epoch(kind)
  kind = clock_kind(kind)
  if kind == "ingame" then return floor((ingame_day() * 24 + ingame_time()) * 3600000) end
  return native("os", "epoch")
end
function os.time(kind)
  if type(kind) == "table" then
    local function field(k, default)
      local v = kind[k]
      if v == nil then
        if default == nil then error("field '" .. k .. "' missing in date table", 2) end
        return default
      end
      if type(v) ~= "number" then error("field '" .. k .. "' is not a number", 2) end
      return floor(v)
    end
    local days = days_from_civil(field("year"), field("month"), field("day"))
    return days * 86400 + field("hour", 12) * 3600 + field("min", 0) * 60 + field("sec", 0)
  end
  kind = clock_kind(kind)
  if kind == "ingame" then return ingame_time() end
  return floor(native("os", "epoch") / 1000)
end
function os.day(kind)
  kind = clock_kind(kind)
  if kind == "ingame" then return ingame_day() end
  return floor(native("os", "epoch") / 86400000)
end

local day_names = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local month_names = { "January", "February", "March", "April", "May", "June", "July", "August",
  "September", "October", "November", "December" }
local function iso_week(t)
  local wd = (t.wday + 5) % 7 + 1 -- Monday 1 .. Sunday 7
  local function weeks_in(y)
    local function p(x) return (x + floor(x / 4) - floor(x / 100) + floor(x / 400)) % 7 end
    return (p(y) == 4 or p(y - 1) == 3) and 53 or 52
  end
  local week, year = floor((t.yday - wd + 10) / 7), t.year
  if week < 1 then year = year - 1; week = weeks_in(year)
  elseif week > weeks_in(year) then year = year + 1; week = 1 end
  return week, year
end
local date_formats = {
  a = function(t) return day_names[t.wday]:sub(1, 3) end,
  A = function(t) return day_names[t.wday] end,
  b = function(t) return month_names[t.month]:sub(1, 3) end,
  B = function(t) return month_names[t.month] end,
  c = "%a %b %e %H:%M:%S %Y",
  C = function(t) return format("%02d", floor(t.year / 100)) end,
  d = function(t) return format("%02d", t.day) end,
  D = "%m/%d/%y",
  e = function(t) return format("%2d", t.day) end,
  F = "%Y-%m-%d",
  g = function(t) local _, y = iso_week(t) return format("%02d", y % 100) end,
  G = function(t) local _, y = iso_week(t) return tostring(y) end,
  h = "%b",
  H = function(t) return format("%02d", t.hour) end,
  I = function(t) return format("%02d", (t.hour + 11) % 12 + 1) end,
  j = function(t) return format("%03d", t.yday) end,
  m = function(t) return format("%02d", t.month) end,
  M = function(t) return format("%02d", t.min) end,
  n = function() return "\n" end,
  p = function(t) return t.hour < 12 and "AM" or "PM" end,
  r = "%I:%M:%S %p",
  R = "%H:%M",
  S = function(t) return format("%02d", t.sec) end,
  t = function() return "\t" end,
  T = "%H:%M:%S",
  u = function(t) return tostring((t.wday + 5) % 7 + 1) end,
  U = function(t) return format("%02d", floor((t.yday + 6 - (t.wday - 1)) / 7)) end,
  V = function(t) return format("%02d", (iso_week(t))) end,
  w = function(t) return tostring(t.wday - 1) end,
  W = function(t) return format("%02d", floor((t.yday + 6 - (t.wday + 5) % 7) / 7)) end,
  x = "%m/%d/%y",
  X = "%H:%M:%S",
  y = function(t) return format("%02d", t.year % 100) end,
  Y = function(t) return tostring(t.year) end,
  z = function() return "+0000" end,
  Z = function() return "UTC" end,
  ["%"] = function() return "%" end,
}
local function strftime(fmt, t)
  return (fmt:gsub("%%(.?)", function(c)
    local f = date_formats[c]
    if f == nil then error("bad argument #1 to 'date' (invalid conversion specifier '%" .. c .. "')", 0) end
    if type(f) == "string" then return strftime(f, t) end
    return f(t)
  end))
end
-- Real-world dates. The machine has no time zone, so local time is UTC, as on most servers.
function os.date(fmt, time)
  fmt = fmt or "%c"
  expect(1, fmt, "string")
  if time ~= nil then expect(2, time, "number") end
  if fmt:sub(1, 1) == "!" then fmt = fmt:sub(2) end
  local t = date_table(floor(time or native("os", "epoch") / 1000))
  if fmt == "*t" then return t end
  local ok, out = native_pcall(strftime, fmt, t)
  if not ok then error(out, 2) end
  return out
end

-- An alarm fires an "alarm" event when the in-game time reaches it.
function os.setAlarm(time)
  expect(1, time, "number")
  if time < 0 or time >= 24 then error("bad argument #1 (number out of range)", 2) end
  return native("os", "setAlarm", time)
end
function os.cancelAlarm(id) native("os", "cancelAlarm", expect(1, id, "number")) end
function os.version() return "wasmCraft OS 0.1" end

-- Each computer gets its own random sequence (the same seed everywhere would make rednet's random
-- message IDs collide between computers).
math.randomseed((native("os", "epoch") % 2147483647) + native("os", "getComputerID") * 7919)
for _ = 1, 3 do math.random() end
-- Hand the machine to another WebAssembly program; the OS boots again when it ends.
function os.exec(path) native("os", "exec", expect(1, path, "string")) end

function sleep(t)
  local id = os.startTimer(t or 0)
  repeat
    local _, got = os.pullEvent("timer")
  until got == id
end
os.sleep = sleep

-- write / print / read ----------------------------------------------------------------------------

function write(text)
  text = tostring(text)
  local w, h = term.getSize()
  local x, y = term.getCursorPos()
  local lines = 0
  local function newline()
    if y + 1 <= h then
      term.setCursorPos(1, y + 1)
    else
      term.setCursorPos(1, h)
      term.scroll(1)
    end
    x, y = term.getCursorPos()
    lines = lines + 1
  end
  while #text > 0 do
    local ws = text:match("^[ \t]+")
    if ws then
      term.write(ws)
      x, y = term.getCursorPos()
      text = text:sub(#ws + 1)
    end
    if text:sub(1, 1) == "\n" then
      newline()
      text = text:sub(2)
    end
    local word = text:match("^[^ \t\n]+")
    if word then
      text = text:sub(#word + 1)
      if #word > w then
        while #word > 0 do
          if x > w then newline() end
          term.write(word)
          word = word:sub(w - x + 2)
          x, y = term.getCursorPos()
        end
      else
        if x + #word - 1 > w then newline() end
        term.write(word)
        x, y = term.getCursorPos()
      end
    end
  end
  return lines
end

function print(...)
  local n = select("#", ...)
  local lines = 0
  for i = 1, n do
    local s = tostring((select(i, ...)))
    if i < n then s = s .. "\t" end
    lines = lines + write(s)
  end
  return lines + write("\n")
end

function printError(...)
  local old
  if term.isColour() then
    old = term.getTextColour()
    term.setTextColour(colors.red)
  end
  print(...)
  if old then term.setTextColour(old) end
end

function read(replace, history, complete, default)
  if replace ~= nil then expect(1, replace, "string") end
  term.setCursorBlink(true)
  local line = default or ""
  local pos = #line
  local hist_pos
  local w = term.getSize()
  local sx, sy = term.getCursorPos()
  local scroll = 0

  local function redraw(clear)
    local cursor = pos - scroll
    if sx + cursor >= w then scroll = sx + pos - w
    elseif cursor < 0 then scroll = pos end
    term.setCursorPos(sx, sy)
    local shown = line:sub(scroll + 1, scroll + w - sx + 1)
    if replace then shown = replace:sub(1, 1):rep(#shown) end
    if clear then shown = (" "):rep(#shown) end
    term.write(shown)
    term.write((" "):rep(math.max(0, w - sx - #shown + 1)))
    local _, cy = term.getCursorPos()
    term.setCursorPos(sx + pos - scroll, cy)
  end

  redraw()
  while true do
    local ev, a = os.pullEvent()
    if ev == "char" then
      line = line:sub(1, pos) .. a .. line:sub(pos + 1)
      pos = pos + 1
      redraw()
    elseif ev == "paste" then
      line = line:sub(1, pos) .. a .. line:sub(pos + 1)
      pos = pos + #a
      redraw()
    elseif ev == "key" then
      if a == keys.enter or a == keys.numPadEnter then
        break
      elseif a == keys.left then
        if pos > 0 then pos = pos - 1; redraw() end
      elseif a == keys.right then
        if pos < #line then pos = pos + 1; redraw() end
      elseif a == keys.home then
        pos = 0; redraw()
      elseif a == keys["end"] then
        pos = #line; redraw()
      elseif a == keys.backspace then
        if pos > 0 then
          redraw(true)
          line = line:sub(1, pos - 1) .. line:sub(pos + 1)
          pos = pos - 1
          redraw()
        end
      elseif a == keys.delete then
        if pos < #line then
          redraw(true)
          line = line:sub(1, pos) .. line:sub(pos + 2)
          redraw()
        end
      elseif (a == keys.up or a == keys.down) and history and #history > 0 then
        redraw(true)
        if a == keys.up then
          hist_pos = hist_pos and math.max(1, hist_pos - 1) or #history
        elseif hist_pos then
          hist_pos = hist_pos < #history and hist_pos + 1 or nil
        end
        line = hist_pos and history[hist_pos] or ""
        pos = #line
        redraw()
      elseif a == keys.tab and complete then
        local options = complete(line)
        if options and options[1] then
          line = line .. options[1]
          pos = #line
          redraw()
        end
      end
    elseif ev == "term_resize" then
      w = term.getSize()
      redraw()
    end
  end
  local _, cy = term.getCursorPos()
  term.setCursorBlink(false)
  term.setCursorPos(w + 1, cy)
  print()
  return line
end

-- fs ----------------------------------------------------------------------------------------------

local fs_methods = {
  "list", "exists", "isDir", "isReadOnly", "getSize", "getFreeSpace", "getCapacity", "getDrive",
  "makeDir", "delete", "move", "copy", "attributes",
}
fs = {}
for _, m in ipairs(fs_methods) do
  fs[m] = function(...) return native("fs", m, ...) end
end

function fs.combine(base, ...)
  local parts = { base, ... }
  local out = {}
  for _, p in ipairs(parts) do
    for seg in tostring(p):gmatch("[^/\\]+") do
      if seg == ".." then
        if #out > 0 and out[#out] ~= ".." then out[#out] = nil else out[#out + 1] = ".." end
      elseif seg ~= "." then
        out[#out + 1] = seg
      end
    end
  end
  return concat(out, "/")
end
function fs.getName(path)
  local name = fs.combine(path):match("([^/]+)$")
  return name or "root"
end
function fs.getDir(path)
  local p = fs.combine(path)
  if p == "" then return ".." end
  return p:match("^(.*)/[^/]+$") or ""
end
function fs.isDriveRoot(path)
  local p = fs.combine(path)
  return p == "" or p == "rom"
end

local function wildcard_pattern(part)
  return "^" .. part:gsub("[%^%$%(%)%%%.%[%]%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".") .. "$"
end
function fs.find(pattern)
  local parts = {}
  for seg in fs.combine(pattern):gmatch("[^/]+") do parts[#parts + 1] = seg end
  local found = {}
  local function walk(dir, i)
    if i > #parts then found[#found + 1] = dir; return end
    if not fs.isDir(dir) then return end
    local pat = wildcard_pattern(parts[i])
    for _, name in ipairs(fs.list(dir)) do
      if name:match(pat) then walk(fs.combine(dir, name), i + 1) end
    end
  end
  walk("", 1)
  table.sort(found)
  return found
end

function fs.open(path, mode)
  expect(1, path, "string")
  expect(2, mode, "string")
  local binary = mode:find("b", 1, true) ~= nil
  local m = mode:gsub("b", ""):gsub("%+", "")
  if m == "r" then
    local data, err = native("fs", "readFile", path)
    if not data then return nil, err end
    local at = 1
    local open = true
    local h = {}
    local function check() if not open then error("attempt to use a closed file", 3) end end
    function h.readLine(keep_newline)
      check()
      if at > #data then return nil end
      local nl = data:find("\n", at, true)
      local line
      if nl then
        line = keep_newline and data:sub(at, nl) or data:sub(at, nl - 1)
        at = nl + 1
      else
        line = data:sub(at)
        at = #data + 1
      end
      if not keep_newline then line = line:gsub("\r$", "") end
      return line
    end
    function h.readAll()
      check()
      if at > #data then return binary and nil or "" end
      local rest = data:sub(at)
      at = #data + 1
      return rest
    end
    function h.read(count)
      check()
      if at > #data then return nil end
      if count == nil then
        if binary then
          local b = data:byte(at)
          at = at + 1
          return b
        end
        count = 1
      end
      local s = data:sub(at, at + count - 1)
      at = at + count
      return s
    end
    function h.seek(whence, offset)
      check()
      whence, offset = whence or "cur", offset or 0
      local base = (whence == "set" and 0) or (whence == "end" and #data) or (at - 1)
      at = math.max(0, base + offset) + 1
      return at - 1
    end
    function h.close() open = false end
    return h
  elseif m == "w" or m == "a" then
    local append = m == "a"
    local ok, err = native("fs", "writeFile", path, "", append)
    if not ok then return nil, err end
    local buf = {}
    local open = true
    local h = {}
    local function check() if not open then error("attempt to use a closed file", 3) end end
    function h.write(v)
      check()
      if binary and type(v) == "number" then v = string.char(v % 256) end
      buf[#buf + 1] = tostring(v)
    end
    function h.writeLine(v) check(); buf[#buf + 1] = tostring(v) .. "\n" end
    function h.flush()
      check()
      if #buf > 0 then
        local ok2, err2 = native("fs", "writeFile", path, concat(buf), true)
        buf = {}
        if not ok2 then error(err2, 2) end
      end
    end
    function h.close()
      if open then h.flush(); open = false end
    end
    return h
  end
  error("Unsupported mode " .. mode, 2)
end

-- textutils ---------------------------------------------------------------------------------------

textutils = {}
local lua_keywords = {}
for kw in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
  lua_keywords[kw] = true
end

local function serialize(v, indent, seen, compact)
  local t = type(v)
  if t == "string" then return format("%q", v)
  elseif t == "number" then
    if v ~= v then return "0/0" elseif v == huge then return "1/0" elseif v == -huge then return "-1/0" end
    if v == floor(v) and v > -1e15 and v < 1e15 then return format("%d", v) end
    return format("%.17g", v)
  elseif t == "boolean" or t == "nil" then return tostring(v)
  elseif t == "table" then
    if seen[v] then error("Cannot serialize table with recursive entries", 0) end
    seen[v] = true
    if next(v) == nil then seen[v] = nil; return "{}" end
    local nl, sp, inner = "\n", indent .. "  ", " = "
    if compact then nl, sp, inner = "", "", "=" end
    local out = { "{" .. nl }
    local n = #v
    for i = 1, n do out[#out + 1] = sp .. serialize(v[i], sp, seen, compact) .. "," .. nl end
    local keys_sorted = {}
    for k in pairs(v) do
      if not (type(k) == "number" and k >= 1 and k <= n and k == floor(k)) then keys_sorted[#keys_sorted + 1] = k end
    end
    table.sort(keys_sorted, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys_sorted) do
      local key
      if type(k) == "string" and k:match("^[%a_][%w_]*$") and not lua_keywords[k] then key = k
      else key = "[ " .. serialize(k, sp, seen, compact) .. " ]" end
      out[#out + 1] = sp .. key .. inner .. serialize(v[k], sp, seen, compact) .. "," .. nl
    end
    out[#out + 1] = (compact and "" or indent) .. "}"
    seen[v] = nil
    return concat(out)
  end
  error("Cannot serialize type " .. t, 0)
end
function textutils.serialize(v, opts)
  return serialize(v, "", {}, type(opts) == "table" and opts.compact)
end
textutils.serialise = textutils.serialize
function textutils.unserialize(s)
  expect(1, s, "string")
  local fn = loadstring("return " .. s, "unserialize")
  if not fn then return nil end
  setfenv(fn, {})
  local ok, v = pcall(fn)
  if ok then return v end
  return nil
end
textutils.unserialise = textutils.unserialize

-- JSON. Strings are bytes, as in CC: bytes 128-255 go out as \u0080-ÿ unless the caller asks for
-- UTF-8, and come back in as the same bytes.
textutils.json_null = setmetatable({}, { __tostring = function() return "json_null" end })
textutils.empty_json_array = setmetatable({}, { __tostring = function() return "empty_json_array" end,
  __newindex = function() error("attempt to mutate textutils.empty_json_array", 2) end })

local json_escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n",
  ["\r"] = "\\r", ["\t"] = "\\t" }
local function json_string(v, unicode)
  local pattern = unicode and '[%c"\\]' or '[%c"\\\128-\255]'
  return '"' .. v:gsub(pattern, function(c) return json_escapes[c] or format("\\u%04x", c:byte()) end) .. '"'
end

local function json(v, seen, opts)
  local t = type(v)
  if v == nil or v == textutils.json_null then return "null"
  elseif v == textutils.empty_json_array then return "[]"
  elseif t == "boolean" then return tostring(v)
  elseif t == "number" then
    if v ~= v or v == huge or v == -huge then error("Cannot serialize " .. tostring(v) .. " to JSON", 0) end
    return serialize(v, "", {}, true)
  elseif t == "string" then return json_string(v, opts.unicode_strings)
  elseif t == "table" then
    if seen[v] then error("Cannot serialize table with recursive entries", 0) end
    seen[v] = true
    local n, count = #v, 0
    for _ in pairs(v) do count = count + 1 end
    local out = {}
    if n > 0 and count == n then
      for i = 1, n do out[i] = json(v[i], seen, opts) end
      seen[v] = nil
      return "[" .. concat(out, ",") .. "]"
    end
    for k, val in pairs(v) do
      local kt = type(k)
      if kt ~= "string" and kt ~= "number" then error("Cannot serialize key of type " .. kt .. " to JSON", 0) end
      local key = tostring(k)
      if not (opts.nbt_style and key:match("^[%w_%-%.%+]+$")) then key = json_string(key, opts.unicode_strings) end
      out[#out + 1] = key .. ":" .. json(val, seen, opts)
    end
    table.sort(out)
    seen[v] = nil
    return "{" .. concat(out, ",") .. "}"
  end
  error("Cannot serialize type " .. t .. " to JSON", 0)
end
function textutils.serializeJSON(v, opts)
  if type(opts) == "boolean" then opts = { unicode_strings = opts } end
  return json(v, {}, type(opts) == "table" and opts or {})
end
textutils.serialiseJSON = textutils.serializeJSON

local function utf8_char(cp)
  if cp < 0x80 then return string.char(cp)
  elseif cp < 0x800 then return string.char(0xC0 + floor(cp / 64), 0x80 + cp % 64)
  elseif cp < 0x10000 then
    return string.char(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
  end
  return string.char(0xF0 + floor(cp / 262144), 0x80 + floor(cp / 4096) % 64, 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
end

function textutils.unserializeJSON(s, opts)
  expect(1, s, "string")
  opts = opts or {}
  local nbt, keep_null = opts.nbt_style, opts.parse_null
  local empty_array = opts.parse_empty_array ~= false
  local pos = 1

  local function fail(msg)
    local line, col = 1, 1
    for i = 1, pos - 1 do
      if s:sub(i, i) == "\n" then line, col = line + 1, 1 else col = col + 1 end
    end
    error({ json_error = format("%s at line %d, column %d", msg, line, col) }, 0)
  end
  local function skip() pos = s:find("[^ \t\r\n]", pos) or #s + 1 end
  local function peek() return s:sub(pos, pos) end
  local function unexpected()
    if pos > #s then fail("Unexpected end of input") end
    fail(format("Unexpected character %q", peek()))
  end

  local value
  local function quoted(q)
    pos = pos + 1
    local out = {}
    while true do
      local c = s:sub(pos, pos)
      if c == "" then fail("Unterminated string") end
      if c == q then pos = pos + 1; break end
      if c == "\\" then
        local e = s:sub(pos + 1, pos + 1)
        local simple = ({ b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ["/"] = "/", ["\\"] = "\\", ['"'] = '"', ["'"] = "'" })[e]
        if simple then
          out[#out + 1] = simple
          pos = pos + 2
        elseif e == "u" then
          local hex = s:sub(pos + 2, pos + 5)
          if not hex:match("^%x%x%x%x$") then fail("Malformed \\u escape") end
          local cp = tonumber(hex, 16)
          pos = pos + 6
          if cp >= 0xD800 and cp <= 0xDBFF and s:sub(pos, pos + 1) == "\\u" then
            local lo = tonumber(s:sub(pos + 2, pos + 5), 16)
            if lo and lo >= 0xDC00 and lo <= 0xDFFF then
              cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00)
              pos = pos + 6
            end
          end
          out[#out + 1] = cp < 256 and string.char(cp) or utf8_char(cp)
        else
          fail("Unknown escape \\" .. e)
        end
      else
        out[#out + 1] = c
        pos = pos + 1
      end
    end
    return concat(out)
  end
  local function bare()
    local word = s:match("^[%w_%-%.%+]+", pos)
    if not word then unexpected() end
    pos = pos + #word
    return word
  end
  local function number_or_word()
    local start = pos
    local num = s:match("^-?%d+%.?%d*[eE][-+]?%d+", pos) or s:match("^-?%d+%.?%d*", pos) or s:match("^-?%.%d+", pos)
    if num then
      pos = pos + #num
      if nbt then
        local suffix = s:match("^[bBsSlLfFdD]", pos)
        if suffix and not s:match("^[%w_]", pos + 1) then pos = pos + 1 end
      end
      if not nbt or not s:match("^[%w_%-%.%+]", pos) then return tonumber(num) end
      pos = start
    end
    if not nbt then unexpected() end
    local word = bare()
    if word == "true" then return true elseif word == "false" then return false end
    return word
  end
  local function array()
    pos = pos + 1
    skip()
    if nbt and s:match("^[BIL];", pos) then pos = pos + 2; skip() end
    local out, n = {}, 0
    if peek() == "]" then pos = pos + 1; return empty_array and textutils.empty_json_array or out end
    while true do
      n = n + 1
      out[n] = value()
      skip()
      local c = peek()
      pos = pos + 1
      if c == "]" then return out end
      if c ~= "," then pos = pos - 1; unexpected() end
    end
  end
  local function object()
    pos = pos + 1
    skip()
    local out = {}
    if peek() == "}" then pos = pos + 1; return out end
    while true do
      skip()
      local c, key = peek()
      if c == '"' or (nbt and c == "'") then key = quoted(c)
      elseif nbt then key = bare()
      else unexpected() end
      skip()
      if peek() ~= ":" then unexpected() end
      pos = pos + 1
      out[key] = value()
      skip()
      c = peek()
      pos = pos + 1
      if c == "}" then return out end
      if c ~= "," then pos = pos - 1; unexpected() end
    end
  end
  function value()
    skip()
    local c = peek()
    if c == "{" then return object()
    elseif c == "[" then return array()
    elseif c == '"' or (nbt and c == "'") then return quoted(c)
    elseif s:sub(pos, pos + 3) == "null" and not s:match("^[%w_]", pos + 4) then
      pos = pos + 4
      if keep_null then return textutils.json_null end
      return nil
    elseif s:sub(pos, pos + 3) == "true" and not s:match("^[%w_]", pos + 4) then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" and not s:match("^[%w_]", pos + 5) then pos = pos + 5; return false
    end
    return number_or_word()
  end

  local ok, result = native_pcall(function()
    local v = value()
    skip()
    if pos <= #s then unexpected() end
    return v
  end)
  if ok then return result end
  if type(result) == "table" and result.json_error then return nil, result.json_error end
  error(result, 0)
end
textutils.unserialiseJSON = textutils.unserializeJSON

function textutils.urlEncode(str)
  expect(1, str, "string")
  return (str:gsub("\n", "\r\n"):gsub("[^%w%-%.%_%~ ]", function(c) return format("%%%02X", c:byte()) end):gsub(" ", "+"))
end

-- Completions for a partial Lua expression such as "term.setCur" or "str:up", for the lua prompt
-- and read(): the rest of each matching name, with "(" after functions and "." after tables.
function textutils.complete(search, env)
  expect(1, search, "string")
  env = env or _G
  local prefix, sep, part = search:match("^(.-)([%.:]?)([%a_][%w_]*)$")
  if not prefix then
    prefix, sep, part = search:match("^(.-)([%.:])$")
    part = ""
  end
  if not prefix or (prefix ~= "" and not prefix:match("^[%a_][%w_%.]*$")) then return {} end
  local target = env
  if prefix ~= "" then
    for name in prefix:gmatch("[^%.]+") do
      if type(target) ~= "table" then return {} end
      target = target[name]
    end
    if sep == ":" then
      local mt = getmetatable(target)
      target = type(target) == "string" and string or (mt and type(mt.__index) == "table" and mt.__index) or target
    end
  end
  local out, seen = {}, {}
  local function scan(t, methods_only)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do
      if type(k) == "string" and not seen[k] and k:sub(1, #part) == part and k:match("^[%a_][%w_]*$")
        and (not methods_only or type(v) == "function") and not (prefix == "" and lua_keywords[k]) then
        seen[k] = true
        local rest = k:sub(#part + 1)
        if type(v) == "function" then rest = rest .. "("
        elseif type(v) == "table" and not methods_only then rest = rest .. "." end
        out[#out + 1] = rest
      end
    end
  end
  scan(target, sep == ":")
  if target == env then
    local mt = getmetatable(env)
    if mt and type(mt.__index) == "table" then scan(mt.__index) end
  end
  table.sort(out)
  return out
end

function textutils.formatTime(t, twenty_four)
  local h = floor(t)
  local m = floor((t - h) * 60)
  if twenty_four then return format("%d:%02d", h, m) end
  local suffix = h >= 12 and "PM" or "AM"
  h = h % 12
  if h == 0 then h = 12 end
  return format("%d:%02d %s", h, m, suffix)
end

function textutils.slowWrite(text, rate)
  local delay = 1 / (rate or 20)
  text = tostring(text)
  for i = 1, #text do
    write(text:sub(i, i))
    sleep(delay)
  end
end
function textutils.slowPrint(text, rate)
  textutils.slowWrite(text, rate)
  print()
end

function textutils.tabulate(...)
  local w = term.getSize()
  local rows, width = {}, 0
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "table" then
      for _, s in ipairs(v) do width = math.max(width, #tostring(s) + 1) end
    end
  end
  local cols = math.max(1, floor(w / width))
  local colour = term.isColour()
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "number" then
      if colour then term.setTextColour(v) end
    elseif type(v) == "table" then
      for n, s in ipairs(v) do
        s = tostring(s)
        if n % cols == 0 or n == #v then
          print(s)
        else
          write(s .. (" "):rep(width - #s))
        end
      end
      rows[#rows + 1] = v
    end
  end
end
textutils.pagedTabulate = textutils.tabulate
function textutils.pagedPrint(text) return print(text) end

-- program loading ---------------------------------------------------------------------------------

function loadfile(path, env)
  expect(1, path, "string")
  local data, err = native("fs", "readFile", path)
  if not data then return nil, err end
  local fn, err2 = loadstring(data, "@" .. fs.combine(path))
  if not fn then return nil, err2 end
  if env then setfenv(fn, env) end
  return fn
end

function dofile(path)
  local fn, err = loadfile(path, getfenv(2))
  if not fn then error(err, 2) end
  return fn()
end

function os.run(env, path, ...)
  expect(1, env, "table")
  expect(2, path, "string")
  setmetatable(env, { __index = _G })
  local fn, err = loadfile(path, env)
  if not fn then
    printError(err)
    return false
  end
  local ok, err2 = pcall(fn, ...)
  if not ok then
    if err2 and err2 ~= "" then printError(err2) end
    return false
  end
  return true
end

function os.loadAPI(path)
  local name = fs.getName(path):gsub("%.lua$", "")
  local env = setmetatable({}, { __index = _G })
  local fn, err = loadfile(path, env)
  if not fn then printError(err); return false end
  local ok, err2 = pcall(fn)
  if not ok then printError(err2); return false end
  local api = {}
  for k, v in pairs(env) do if k ~= "_ENV" then api[k] = v end end
  _G[name] = api
  return true
end
function os.unloadAPI(name) _G[name] = nil end

package = { loaded = {}, path = "?;?.lua;?/init.lua;/rom/modules/main/?;/rom/modules/main/?.lua" }
function require(name)
  expect(1, name, "string")
  if package.loaded[name] ~= nil then return package.loaded[name] end
  local file = name:gsub("%.", "/")
  local base = (shell and shell.dir and shell.dir()) or ""
  local tried = {}
  for pattern in package.path:gmatch("[^;]+") do
    local path = pattern:gsub("%?", file)
    if path:sub(1, 1) ~= "/" then path = fs.combine(base, path) end
    if fs.exists(path) and not fs.isDir(path) then
      local fn, err = loadfile(path, setmetatable({}, { __index = _G }))
      if not fn then error(err, 2) end
      local result = fn(name)
      if result == nil then result = true end
      package.loaded[name] = result
      return result
    end
    tried[#tried + 1] = "  no file '" .. path .. "'"
  end
  error("module '" .. name .. "' not found:\n" .. concat(tried, "\n"), 2)
end

-- parallel ----------------------------------------------------------------------------------------

parallel = {}
local function run_all(fns, need)
  local cos, filters = {}, {}
  for i, f in ipairs(fns) do cos[i] = coroutine.create(f) end
  local alive = #cos
  local ev = { n = 0 }
  while true do
    for i = 1, #cos do
      local co = cos[i]
      if co and (filters[i] == nil or filters[i] == ev[1] or ev[1] == "terminate") then
        local ok, filter = coroutine.resume(co, unpack(ev, 1, ev.n))
        if not ok then error(filter, 0) end
        filters[i] = filter
        if coroutine.status(co) == "dead" then
          cos[i] = false
          alive = alive - 1
          if need == "any" or alive == 0 then return i end
        end
      end
    end
    ev = { os.pullEventRaw() }
    ev.n = table.maxn(ev)
  end
end
function parallel.waitForAny(...) return run_all({ ... }, "any") end
function parallel.waitForAll(...) return run_all({ ... }, "all") end

-- peripheral and redstone -------------------------------------------------------------------------

local sides = { "top", "bottom", "left", "right", "front", "back" }
peripheral = {}
function peripheral.getNames()
  local ok, names = pcall(native, "peripheral", "getNames")
  return ok and names or {}
end
function peripheral.isPresent(name) return peripheral.getType(name) ~= nil end
function peripheral.getType(name)
  if type(name) == "table" then
    local mt = getmetatable(name)
    return mt and mt.type
  end
  local ok, t = pcall(native, "peripheral", "getType", expect(1, name, "string"))
  if ok then return t end
  return nil
end
function peripheral.getMethods(name)
  local ok, m = pcall(native, "peripheral", "getMethods", expect(1, name, "string"))
  return ok and m or nil
end
function peripheral.getName(p)
  local mt = getmetatable(p)
  return mt and mt.name
end
function peripheral.call(name, method, ...)
  expect(1, name, "string")
  expect(2, method, "string")
  return native("peripheral", "call", name, method, ...)
end
function peripheral.wrap(name)
  local methods = peripheral.getMethods(expect(1, name, "string"))
  if not methods then return nil end
  local p = setmetatable({}, { name = name, type = peripheral.getType(name), __name = "peripheral" })
  for _, m in ipairs(methods) do
    p[m] = function(...) return native("peripheral", "call", name, m, ...) end
  end
  return p
end
function peripheral.find(ty, filter)
  local found = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == ty then
      local p = peripheral.wrap(name)
      if p and (not filter or filter(name, p)) then found[#found + 1] = p end
    end
  end
  return unpack(found)
end

redstone = {}
function redstone.getSides() return { unpack(sides) } end
for _, m in ipairs({ "getInput", "getOutput", "setOutput", "getAnalogInput", "getAnalogOutput", "setAnalogOutput",
  "getAnalogueInput", "getAnalogueOutput", "setAnalogueOutput" }) do
  redstone[m] = function(...) return native("redstone", (m:gsub("Analogue", "Analog")), ...) end
end
rs = redstone

-- turtle ------------------------------------------------------------------------------------------

if native("os", "isTurtle") then
  turtle = {}
  for _, m in ipairs({
    "forward", "back", "up", "down", "turnLeft", "turnRight", "dig", "digUp", "digDown", "place",
    "placeUp", "placeDown", "detect", "detectUp", "detectDown", "inspect", "inspectUp", "inspectDown",
    "compare", "compareUp", "compareDown", "compareTo", "select", "getSelectedSlot", "getItemCount",
    "getItemSpace", "getItemDetail", "drop", "dropUp", "dropDown", "suck", "suckUp", "suckDown",
    "refuel", "getFuelLevel", "getFuelLimit", "transferTo", "attack", "attackUp", "attackDown",
    "equipLeft", "equipRight", "getEquippedLeft", "getEquippedRight", "craft", "getPosition", "getFacing",
  }) do
    turtle[m] = function(...) return native("turtle", m, ...) end
  end
end

-- APIs in /rom/apis load as globals, as os.loadAPI does.
for _, file in ipairs(fs.list("rom/apis")) do
  if not fs.isDir(fs.combine("rom/apis", file)) then os.loadAPI(fs.combine("rom/apis", file)) end
end
for _, name in ipairs({ "string", "table", "math", "coroutine", "os", "io", "bit32", "utf8" }) do
  package.loaded[name] = _G[name]
end
if fs.exists(".settings") then settings.load(".settings") end

-- start -------------------------------------------------------------------------------------------

-- The machine's event loop runs in Rust (lua-os), which calls __wc_step with each event. Between steps
-- no Lua is running: every program waits inside this coroutine, which lives in Lua's heap, so the
-- whole computer can be saved at any wait and resumed later, even after a server restart.
local main = coroutine.create(function()
  local ok, err = pcall(function()
    term.clear()
    term.setCursorPos(1, 1)
    local shell_ok
    parallel.waitForAny(function()
      shell_ok = os.run({}, "rom/programs/shell.lua")
    end, rednet.run)
    if not shell_ok then
      print("Press any key to continue")
      os.pullEvent("key")
    end
  end)
  if not ok then
    printError(err)
    print("Press any key to continue")
    os.pullEvent("key")
  end
  os.shutdown()
end)

local filter
function __wc_step(raw)
  local ev = raw and decode_all(raw, 1) or { n = 0 }
  if raw and not (filter == nil or ev[1] == filter or ev[1] == "terminate") then return end
  local ok, f = coroutine.resume(main, unpack(ev, 1, ev.n))
  if not ok then
    pcall(printError, f)
    native("os", "shutdown")
  elseif coroutine.status(main) == "dead" then
    native("os", "shutdown")
  else
    filter = f
  end
end

-- Hibernation: unless the "hibernate" setting is "off", this computer is saved when its chunk unloads
-- or the server stops, and carries on where it was when it loads again.
native("os", "__resumable", settings.get("hibernate", "auto") ~= "off")
