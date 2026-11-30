-- settings: named values that programs read and players change with the `set` program. Saved to
-- /.settings (load and save take another path), and loaded again at boot.

local values, definitions = {}, {}
local allowed = { number = true, string = true, boolean = true, table = true }

local function copy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then error("Cannot store a table with recursive entries", 4) end
  seen[v] = true
  local out = {}
  for k, val in pairs(v) do
    local tv = type(val)
    if not allowed[tv] then error("Cannot store a value of type " .. tv, 4) end
    out[copy(k, seen)] = copy(val, seen)
  end
  seen[v] = nil
  return out
end

local function check_name(name)
  if type(name) ~= "string" then error("bad argument #1 (string expected, got " .. type(name) .. ")", 3) end
end

function define(name, options)
  check_name(name)
  options = options or {}
  if type(options) ~= "table" then error("bad argument #2 (table expected, got " .. type(options) .. ")", 2) end
  local ty = options.type
  if ty ~= nil and not allowed[ty] then error("Unknown type " .. tostring(ty), 2) end
  if options.description ~= nil and type(options.description) ~= "string" then
    error("description must be a string", 2)
  end
  if ty and options.default ~= nil and type(options.default) ~= ty then
    error("default must be a " .. ty, 2)
  end
  definitions[name] = { description = options.description, default = copy(options.default), type = ty }
  -- A value saved before its definition existed must still fit it.
  if ty and values[name] ~= nil and type(values[name]) ~= ty then values[name] = nil end
end

function undefine(name)
  check_name(name)
  definitions[name] = nil
end

function set(name, value)
  check_name(name)
  local tv = type(value)
  if not allowed[tv] then
    error("bad argument #2 (number, string, boolean or table expected, got " .. tv .. ")", 2)
  end
  local def = definitions[name]
  if def and def.type and tv ~= def.type then
    error(("bad argument #2 (%s expected, got %s)"):format(def.type, tv), 2)
  end
  values[name] = copy(value)
end

function get(name, default)
  check_name(name)
  local v = values[name]
  if v ~= nil then return copy(v) end
  if default ~= nil then return default end
  local def = definitions[name]
  if def then return copy(def.default) end
  return nil
end

function getDetails(name)
  check_name(name)
  local def = definitions[name] or {}
  return {
    description = def.description, default = copy(def.default), type = def.type,
    value = get(name), changed = values[name] ~= nil,
  }
end

function unset(name)
  check_name(name)
  values[name] = nil
end

function clear() values = {} end

function getNames()
  local seen, out = {}, {}
  for _, t in ipairs({ values, definitions }) do
    for k in pairs(t) do
      if not seen[k] then seen[k] = true; out[#out + 1] = k end
    end
  end
  table.sort(out)
  return out
end

function load(path)
  path = path or ".settings"
  local h = fs.open(path, "r")
  if not h then return false end
  local data = textutils.unserialize(h.readAll())
  h.close()
  if type(data) ~= "table" then return false end
  for k, v in pairs(data) do
    local def = definitions[k]
    if type(k) == "string" and allowed[type(v)] and not (def and def.type and type(v) ~= def.type) then
      values[k] = v
    end
  end
  return true
end

function save(path)
  path = path or ".settings"
  local h = fs.open(path, "w")
  if not h then return false end
  h.write(textutils.serialize(values))
  h.close()
  return true
end
