-- utf8: Lua 5.3's UTF-8 functions. Strings stay byte strings; these read and write UTF-8 in them.

local floor, schar, sbyte = math.floor, string.char, string.byte

charpattern = "[%z\1-\127\194-\244][\128-\191]*"

local function is_cont(b) return b ~= nil and b >= 0x80 and b <= 0xBF end

-- The code point starting at byte i and the byte after it, or nil for invalid UTF-8.
local function decode(s, i)
  local c = sbyte(s, i)
  if c == nil then return nil end
  if c < 0x80 then return c, i + 1 end
  local extra, cp, min
  if c >= 0xF8 then return nil
  elseif c >= 0xF0 then extra, cp, min = 3, c - 0xF0, 0x10000
  elseif c >= 0xE0 then extra, cp, min = 2, c - 0xE0, 0x800
  elseif c >= 0xC0 then extra, cp, min = 1, c - 0xC0, 0x80
  else return nil end
  for k = 1, extra do
    local b = sbyte(s, i + k)
    if not is_cont(b) then return nil end
    cp = cp * 64 + (b - 0x80)
  end
  if cp < min or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) then return nil end
  return cp, i + extra + 1
end

local function position(i, len)
  if i < 0 then return math.max(len + i + 1, 0) end
  return i
end

function char(...)
  local out = {}
  for i = 1, select("#", ...) do
    local cp = select(i, ...)
    if type(cp) ~= "number" or cp < 0 or cp > 0x7FFFFFFF then
      error(("bad argument #%d to 'char' (value out of range)"):format(i), 2)
    end
    cp = floor(cp)
    if cp < 0x80 then out[i] = schar(cp)
    elseif cp < 0x800 then out[i] = schar(0xC0 + floor(cp / 64), 0x80 + cp % 64)
    elseif cp < 0x10000 then out[i] = schar(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
    else
      out[i] = schar(0xF0 + floor(cp / 262144), 0x80 + floor(cp / 4096) % 64, 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
    end
  end
  return table.concat(out)
end

function codes(s)
  if type(s) ~= "string" then error("bad argument #1 to 'codes' (string expected)", 2) end
  return function(str, i)
    if i > 0 then
      i = i + 1
      while is_cont(sbyte(str, i)) do i = i + 1 end
    else
      i = 1
    end
    if i > #str then return nil end
    local cp = decode(str, i)
    if cp == nil then error("invalid UTF-8 code", 2) end
    return i, cp
  end, s, 0
end

function codepoint(s, i, j)
  if type(s) ~= "string" then error("bad argument #1 to 'codepoint' (string expected)", 2) end
  i = position(i or 1, #s)
  j = position(j or i, #s)
  if i < 1 then error("bad argument #2 to 'codepoint' (out of range)", 2) end
  if j > #s then error("bad argument #3 to 'codepoint' (out of range)", 2) end
  local out, n = {}, 0
  while i <= j do
    local cp, nxt = decode(s, i)
    if cp == nil then error("invalid UTF-8 code", 2) end
    n = n + 1
    out[n] = cp
    i = nxt
  end
  return unpack(out, 1, n)
end

function len(s, i, j)
  if type(s) ~= "string" then error("bad argument #1 to 'len' (string expected)", 2) end
  i = position(i or 1, #s)
  j = position(j or -1, #s)
  local n = 0
  while i <= j do
    local cp, nxt = decode(s, i)
    if cp == nil then return nil, i end
    n = n + 1
    i = nxt
  end
  return n
end

function offset(s, n, i)
  if type(s) ~= "string" then error("bad argument #1 to 'offset' (string expected)", 2) end
  i = position(i or (n >= 0 and 1 or #s + 1), #s)
  if i < 1 or i > #s + 1 then error("bad argument #3 to 'offset' (position out of range)", 2) end
  if n == 0 then
    while i > 1 and is_cont(sbyte(s, i)) do i = i - 1 end
    return i
  end
  if is_cont(sbyte(s, i)) then error("initial position is a continuation byte", 2) end
  if n < 0 then
    while n < 0 and i > 1 do
      repeat i = i - 1 until i <= 1 or not is_cont(sbyte(s, i))
      n = n + 1
    end
  else
    n = n - 1
    while n > 0 and i <= #s do
      repeat i = i + 1 until not is_cont(sbyte(s, i))
      n = n - 1
    end
  end
  if n == 0 then return i end
  return nil
end
