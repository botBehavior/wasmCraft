-- The wasmCraft shell: a prompt, a program path, aliases and the `shell` API.

local dir = ""
local path = ".:/rom/programs:/rom/programs/rednet"
if turtle then path = path .. ":/rom/programs/turtle" end
local aliases = {
  ls = "list", dir = "list", cp = "copy", mv = "move", rm = "delete", clr = "clear", rs = "redstone",
  sh = "shell", cat = "type",
}
local running = {}
local exiting = false
local history = {}

shell = {}

function shell.dir() return dir end
function shell.setDir(d)
  local p = fs.combine(d)
  if not fs.isDir(p) then error("Not a directory", 2) end
  dir = p
end
function shell.path() return path end
function shell.setPath(p) path = p end
function shell.aliases()
  local copy = {}
  for k, v in pairs(aliases) do copy[k] = v end
  return copy
end
function shell.setAlias(name, program) aliases[name] = program end
function shell.clearAlias(name) aliases[name] = nil end
function shell.exit() exiting = true end
function shell.getRunningProgram() return running[#running] end

function shell.resolve(p)
  if p:sub(1, 1) == "/" or p:sub(1, 1) == "\\" then return fs.combine(p) end
  return fs.combine(dir, p)
end

function shell.resolveProgram(name)
  name = aliases[name] or name
  if name:find("[/\\]") then
    local p = shell.resolve(name)
    if fs.exists(p) and not fs.isDir(p) then return p end
    if fs.exists(p .. ".lua") then return p .. ".lua" end
    return nil
  end
  for entry in path:gmatch("[^:]+") do
    local base = entry == "." and dir or shell.resolve(entry)
    local p = fs.combine(base, name)
    if fs.exists(p) and not fs.isDir(p) then return p end
    if fs.exists(p .. ".lua") then return p .. ".lua" end
  end
  return nil
end

function shell.programs(hidden)
  local seen, out = {}, {}
  for entry in path:gmatch("[^:]+") do
    local base = entry == "." and dir or shell.resolve(entry)
    if fs.isDir(base) then
      for _, f in ipairs(fs.list(base)) do
        local full = fs.combine(base, f)
        if not fs.isDir(full) then
          local name = f:gsub("%.lua$", "")
          if not seen[name] and (hidden or name:sub(1, 1) ~= ".") and name ~= "shell" then
            seen[name] = true
            out[#out + 1] = name
          end
        end
      end
    end
  end
  table.sort(out)
  return out
end

local function tokenise(line)
  local words, quoted = {}, false
  for match in (line .. '"'):gmatch('(.-)"') do
    if quoted then
      words[#words + 1] = match
    else
      for w in match:gmatch("[^ \t]+") do words[#words + 1] = w end
    end
    quoted = not quoted
  end
  return words
end

function shell.execute(name, ...)
  local program = shell.resolveProgram(name)
  if not program then
    printError("No such program")
    return false
  end
  running[#running + 1] = program
  local ok = os.run(setmetatable({ shell = shell, arg = { [0] = name, ... } }, { __index = _G }), program, ...)
  running[#running] = nil
  -- A program's picture goes when it ends, so the shell is visible again.
  if #running == 0 then display.clear() end
  return ok
end

function shell.run(...)
  local words = tokenise(table.concat({ ... }, " "))
  if not words[1] then return false end
  return shell.execute(unpack(words))
end

local function prompt_colour(c)
  if term.isColour() then term.setTextColour(c) end
end

local args = { ... }
if #args > 0 then
  return shell.run(unpack(args))
end

prompt_colour(colors.yellow)
print(os.version())
prompt_colour(colors.white)

for _, startup in ipairs({ "startup.lua", "startup" }) do
  if fs.exists(startup) and not fs.isDir(startup) then
    shell.run(startup)
    break
  end
end

while not exiting do
  prompt_colour(colors.yellow)
  write(dir == "" and "> " or ("/" .. dir .. "> "))
  prompt_colour(colors.white)
  local line = read(nil, history)
  if line:match("%S") then
    if history[#history] ~= line then history[#history + 1] = line end
    shell.run(line)
  end
end
