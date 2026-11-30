-- bit32: Lua 5.2's bitwise operations on unsigned 32-bit integers.

local floor = math.floor
local TWO32 = 4294967296
local MAX = TWO32 - 1

local function u32(i, v)
  local n = tonumber(v)
  if n == nil then error(("bad argument #%d (number expected, got %s)"):format(i, type(v)), 3) end
  return floor(n) % TWO32
end

local function count(i, v)
  local n = tonumber(v)
  if n == nil then error(("bad argument #%d (number expected, got %s)"):format(i, type(v)), 3) end
  return floor(n)
end

-- Each operation works four bits at a time from a 16 x 16 table.
local AND, OR, XOR = {}, {}, {}
for a = 0, 15 do
  for b = 0, 15 do
    local x, y, z, p = 0, 0, 0, 1
    for _ = 0, 3 do
      local ab, bb = floor(a / p) % 2, floor(b / p) % 2
      if ab == 1 and bb == 1 then x = x + p end
      if ab == 1 or bb == 1 then y = y + p end
      if ab ~= bb then z = z + p end
      p = p * 2
    end
    AND[a * 16 + b], OR[a * 16 + b], XOR[a * 16 + b] = x, y, z
  end
end

local function combine(t, a, b)
  local r, p = 0, 1
  for _ = 1, 8 do
    r = r + t[(a % 16) * 16 + b % 16] * p
    a, b, p = floor(a / 16), floor(b / 16), p * 16
  end
  return r
end

local function fold(t, start, ...)
  local r = start
  for i = 1, select("#", ...) do r = combine(t, r, u32(i, (select(i, ...)))) end
  return r
end

function band(...) return fold(AND, MAX, ...) end
function bor(...) return fold(OR, 0, ...) end
function bxor(...) return fold(XOR, 0, ...) end
function btest(...) return fold(AND, MAX, ...) ~= 0 end
function bnot(x) return MAX - u32(1, x) end

function lshift(x, n)
  x, n = u32(1, x), count(2, n)
  if n < 0 then return rshift(x, -n) end
  if n >= 32 then return 0 end
  return (x % 2 ^ (32 - n)) * 2 ^ n
end

function rshift(x, n)
  x, n = u32(1, x), count(2, n)
  if n < 0 then return lshift(x, -n) end
  if n >= 32 then return 0 end
  return floor(x / 2 ^ n)
end

function arshift(x, n)
  x, n = u32(1, x), count(2, n)
  if n < 0 then return lshift(x, -n) end
  if x < 2147483648 then return rshift(x, n) end
  if n >= 32 then return MAX end
  return rshift(x, n) + (TWO32 - 2 ^ (32 - n))
end

function lrotate(x, n)
  x, n = u32(1, x), count(2, n) % 32
  if n == 0 then return x end
  return lshift(x, n) + rshift(x, 32 - n)
end

function rrotate(x, n) return lrotate(x, -count(2, n)) end

local function field_args(field, width)
  field, width = floor(field), floor(width or 1)
  if field < 0 then error("bad argument #2 (field cannot be negative)", 3) end
  if width <= 0 then error("bad argument #3 (width must be positive)", 3) end
  if field + width > 32 then error("trying to access non-existent bits", 3) end
  return field, width
end

function extract(n, field, width)
  field, width = field_args(field, width)
  return floor(u32(1, n) / 2 ^ field) % 2 ^ width
end

function replace(n, v, field, width)
  field, width = field_args(field, width)
  n, v = u32(1, n), u32(2, v) % 2 ^ width
  local low = n % 2 ^ field
  local high = n - n % 2 ^ (field + width)
  return high + v * 2 ^ field + low
end
