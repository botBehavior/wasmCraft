-- lua: an interactive Lua prompt. Expressions print their value; exit() leaves.
local running = true
local env = setmetatable({ exit = function() running = false end }, { __index = getfenv() })
local history = {}
if term.isColour() then term.setTextColour(colors.yellow) end
print("Interactive Lua prompt.\nCall exit() to exit.")
term.setTextColour(colors.white)
while running do
  if term.isColour() then term.setTextColour(colors.yellow) end
  write("lua> ")
  term.setTextColour(colors.white)
  local line = read(nil, history)
  if line:match("%S") then
    if history[#history] ~= line then history[#history + 1] = line end
    local fn, err = loadstring("return " .. line, "lua")
    if not fn then fn, err = loadstring(line, "lua") end
    if fn then
      setfenv(fn, env)
      local results = { pcall(fn) }
      if results[1] then
        local n = table.maxn(results)
        for i = 2, n do
          local v = results[i]
          if type(v) == "table" then
            local ok, s = pcall(textutils.serialize, v)
            print(ok and s or tostring(v))
          else
            print(tostring(v))
          end
        end
      else
        printError(results[2])
      end
    else
      printError(err)
    end
  end
end
