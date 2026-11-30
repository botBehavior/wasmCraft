-- vector: 3D vectors with arithmetic operators, for positions and directions (gps.locate gives x, y, z).

local methods = {}
local mt = { __index = methods, __name = "vector" }

local function is_vector(v) return getmetatable(v) == mt end
local function check(i, v)
  if not is_vector(v) then error(("bad argument #%d (vector expected, got %s)"):format(i, type(v)), 3) end
  return v
end
local function check_number(i, v)
  if type(v) ~= "number" then error(("bad argument #%d (number expected, got %s)"):format(i, type(v)), 3) end
  return v
end

function new(x, y, z)
  return setmetatable({ x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0 }, mt)
end

function methods.add(a, b) check(1, a); check(2, b); return new(a.x + b.x, a.y + b.y, a.z + b.z) end
function methods.sub(a, b) check(1, a); check(2, b); return new(a.x - b.x, a.y - b.y, a.z - b.z) end
function methods.mul(a, n) check(1, a); check_number(2, n); return new(a.x * n, a.y * n, a.z * n) end
function methods.div(a, n) check(1, a); check_number(2, n); return new(a.x / n, a.y / n, a.z / n) end
function methods.unm(a) check(1, a); return new(-a.x, -a.y, -a.z) end
function methods.dot(a, b) check(1, a); check(2, b); return a.x * b.x + a.y * b.y + a.z * b.z end
function methods.cross(a, b)
  check(1, a); check(2, b)
  return new(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
end
function methods.length(a) check(1, a); return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
function methods.normalize(a)
  local len = methods.length(a)
  if len == 0 then return new(0, 0, 0) end
  return a:div(len)
end
methods.normalise = methods.normalize
function methods.round(a, tolerance)
  check(1, a)
  tolerance = tolerance or 1
  local function r(v) return math.floor((v + tolerance * 0.5) / tolerance) * tolerance end
  return new(r(a.x), r(a.y), r(a.z))
end
function methods.tostring(a) check(1, a); return a.x .. "," .. a.y .. "," .. a.z end
function methods.equals(a, b)
  return is_vector(a) and is_vector(b) and a.x == b.x and a.y == b.y and a.z == b.z
end

mt.__add = methods.add
mt.__sub = methods.sub
mt.__unm = methods.unm
mt.__tostring = methods.tostring
mt.__eq = methods.equals
-- A vector times or divided by a number, in either order for multiplication.
function mt.__mul(a, b)
  if type(a) == "number" then return methods.mul(b, a) end
  return methods.mul(a, b)
end
function mt.__div(a, b) return methods.div(a, b) end
