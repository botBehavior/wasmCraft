-- edit <file>: a full-screen text editor with Lua syntax colouring.
-- Ctrl opens the menu: Save, Run, Exit.

local args = { ... }
if #args < 1 then
  print("Usage: edit <path>")
  return
end
local path = shell.resolve(args[1])
local read_only = fs.isReadOnly(path)
if fs.isDir(path) then
  printError("Cannot edit a directory.")
  return
end
if not fs.exists(path) and not path:find("%.") then
  local with_ext = path .. ".lua"
  if fs.exists(with_ext) or not fs.exists(path) then path = with_ext end
end

local lines = {}
if fs.exists(path) then
  local h = fs.open(path, "r")
  local line = h.readLine()
  while line do
    lines[#lines + 1] = line
    line = h.readLine()
  end
  h.close()
end
if #lines == 0 then lines[1] = "" end

local w, h = term.getSize()
local x, y = 1, 1 -- cursor, in the text
local sx, sy = 0, 0 -- scroll
local running = true
local menu = false
local menu_items = read_only and { "Run", "Exit" } or { "Save", "Run", "Exit" }
local menu_sel = 1
local status = read_only and "Read only" or "Press Ctrl to access menu"
local colour = term.isColour()

local keywords = {}
for kw in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
  keywords[kw] = true
end

local function set(c) if colour then term.setTextColour(c) end end

-- Draw one line with colouring: keywords yellow, strings red, comments green, numbers purple.
local function draw_line(text)
  local i = 1
  while i <= #text do
    local rest = text:sub(i)
    local tok, col
    tok = rest:match("^%-%-.*")
    if tok then col = colors.green end
    if not tok then
      tok = rest:match('^"[^"]*"?') or rest:match("^'[^']*'?")
      if tok then col = colors.red end
    end
    if not tok then
      tok = rest:match("^[%a_][%w_]*")
      if tok then col = keywords[tok] and colors.yellow or colors.white end
    end
    if not tok then
      tok = rest:match("^%d+%.?%d*")
      if tok then col = colors.purple end
    end
    if not tok then
      tok = rest:sub(1, 1)
      col = colors.white
    end
    set(col)
    term.write(tok)
    i = i + #tok
  end
end

local function redraw()
  term.setBackgroundColour(colors.black)
  for row = 1, h - 1 do
    term.setCursorPos(1 - sx, row)
    term.clearLine()
    local line = lines[row + sy]
    if line then draw_line(line) end
  end
  term.setCursorPos(1, h)
  term.clearLine()
  if menu then
    for i, item in ipairs(menu_items) do
      if i == menu_sel then
        set(colors.yellow)
        term.write("[")
        set(colors.white)
        term.write(item)
        set(colors.yellow)
        term.write("]")
      else
        set(colors.white)
        term.write(" " .. item .. " ")
      end
    end
  else
    set(colors.yellow)
    term.write(status)
    local pos = "Ln " .. y
    term.setCursorPos(w - #pos + 1, h)
    term.write(pos)
  end
  set(colors.white)
  term.setCursorPos(x - sx, y - sy)
  term.setCursorBlink(not menu)
end

local function clamp()
  if y < 1 then y = 1 end
  if y > #lines then y = #lines end
  if x < 1 then x = 1 end
  if x > #lines[y] + 1 then x = #lines[y] + 1 end
  if x - sx < 1 then sx = x - 1 elseif x - sx > w then sx = x - w end
  if y - sy < 1 then sy = y - 1 elseif y - sy > h - 1 then sy = y - (h - 1) end
end

local function save()
  local dir = fs.getDir(path)
  if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local f, err = fs.open(path, "w")
  if not f then
    status = "Error saving: " .. tostring(err)
    return false
  end
  for i, line in ipairs(lines) do
    f.write(line)
    if i < #lines then f.write("\n") end
  end
  f.close()
  status = "Saved to " .. path
  return true
end

local function run()
  local tmp = ".edit_run.lua"
  local f = fs.open(tmp, "w")
  f.write(table.concat(lines, "\n"))
  f.close()
  term.setBackgroundColour(colors.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setCursorBlink(false)
  local ok = os.run({ shell = shell }, tmp)
  fs.delete(tmp)
  set(colors.yellow)
  print(ok and "Program finished." or "Program errored.")
  set(colors.white)
  print("Press any key to continue")
  os.pullEvent("key")
  status = "Press Ctrl to access menu"
end

local function choose(item)
  if item == "Save" then
    save()
  elseif item == "Run" then
    run()
  elseif item == "Exit" then
    running = false
  end
end

local function insert(text)
  if read_only then return end
  local line = lines[y]
  lines[y] = line:sub(1, x - 1) .. text .. line:sub(x)
  x = x + #text
end

term.clear()
redraw()
while running do
  local ev, a = os.pullEvent()
  if ev == "key" then
    if menu then
      if a == keys.left then
        menu_sel = menu_sel > 1 and menu_sel - 1 or #menu_items
      elseif a == keys.right then
        menu_sel = menu_sel < #menu_items and menu_sel + 1 or 1
      elseif a == keys.enter then
        menu = false
        choose(menu_items[menu_sel])
      elseif a == keys.leftCtrl or a == keys.rightCtrl then
        menu = false
      end
    elseif a == keys.leftCtrl or a == keys.rightCtrl then
      menu = true
      menu_sel = 1
    elseif a == keys.up then y = y - 1
    elseif a == keys.down then y = y + 1
    elseif a == keys.left then
      if x > 1 then x = x - 1 elseif y > 1 then y = y - 1; x = #lines[y] + 1 end
    elseif a == keys.right then
      if x <= #lines[y] then x = x + 1 elseif y < #lines then y = y + 1; x = 1 end
    elseif a == keys.home then x = 1
    elseif a == keys["end"] then x = #lines[y] + 1
    elseif a == keys.pageUp then y = y - (h - 1)
    elseif a == keys.pageDown then y = y + (h - 1)
    elseif not read_only then
      if a == keys.enter then
        local line = lines[y]
        local indent = line:match("^%s*")
        lines[y] = line:sub(1, x - 1)
        table.insert(lines, y + 1, indent .. line:sub(x))
        y = y + 1
        x = #indent + 1
      elseif a == keys.backspace then
        if x > 1 then
          local line = lines[y]
          lines[y] = line:sub(1, x - 2) .. line:sub(x)
          x = x - 1
        elseif y > 1 then
          x = #lines[y - 1] + 1
          lines[y - 1] = lines[y - 1] .. lines[y]
          table.remove(lines, y)
          y = y - 1
        end
      elseif a == keys.delete then
        local line = lines[y]
        if x <= #line then
          lines[y] = line:sub(1, x - 1) .. line:sub(x + 1)
        elseif y < #lines then
          lines[y] = line .. lines[y + 1]
          table.remove(lines, y + 1)
        end
      elseif a == keys.tab then
        insert("  ")
      end
    end
    clamp()
    redraw()
  elseif ev == "char" and not menu then
    insert(a)
    clamp()
    redraw()
  elseif ev == "paste" and not menu then
    insert(a)
    clamp()
    redraw()
  elseif ev == "term_resize" then
    w, h = term.getSize()
    clamp()
    redraw()
  end
end

term.setBackgroundColour(colors.black)
term.clear()
term.setCursorPos(1, 1)
term.setCursorBlink(false)
