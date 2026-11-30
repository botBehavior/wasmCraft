-- window: terminal objects that draw into a rectangle of another terminal (the screen, a monitor, or
-- another window). Each remembers what it shows, so it can be hidden, moved, resized and redrawn.

local hex = "0123456789abcdef"
local to_blit = {}
for i = 0, 15 do to_blit[2 ^ i] = hex:sub(i + 1, i + 1) end

local function check_colour(i, c)
  if type(c) ~= "number" then error(("bad argument #%d (number expected, got %s)"):format(i, type(c)), 3) end
  if not to_blit[c] then error("Invalid colour (got " .. c .. ")", 3) end
  return c
end

local function check_number(i, v)
  if type(v) ~= "number" then error(("bad argument #%d (number expected, got %s)"):format(i, type(v)), 3) end
  return math.floor(v)
end

function create(parent, x, y, width, height, visible)
  if type(parent) ~= "table" then error("bad argument #1 (table expected, got " .. type(parent) .. ")", 2) end
  x, y = check_number(2, x), check_number(3, y)
  width, height = check_number(4, width), check_number(5, height)
  if visible == nil then visible = true end

  local text, fg, bg = {}, {}, {}
  local cx, cy, blink = 1, 1, false
  local text_colour, back_colour = colors.white, colors.black
  local palette = {}
  for i = 0, 15 do palette[2 ^ i] = { term.nativePaletteColour(2 ^ i) } end

  local function blank(w)
    return (" "):rep(w), to_blit[text_colour]:rep(w), to_blit[back_colour]:rep(w)
  end
  for i = 1, height do text[i], fg[i], bg[i] = blank(width) end

  local function draw_line(i)
    parent.setCursorPos(x, y + i - 1)
    parent.blit(text[i], fg[i], bg[i])
  end
  local function draw_all()
    for i = 1, height do draw_line(i) end
  end
  local function update_cursor()
    local inside = cx >= 1 and cy >= 1 and cx <= width and cy <= height
    parent.setCursorPos(x + cx - 1, y + cy - 1)
    parent.setTextColour(text_colour)
    parent.setCursorBlink(blink and inside)
  end
  local function update_palette()
    for c, p in pairs(palette) do parent.setPaletteColour(c, p[1], p[2], p[3]) end
  end

  -- Put text with its colours at the cursor, clipped to the window, and move the cursor past it.
  local function put(s, f, b)
    local n = #s
    if cy >= 1 and cy <= height then
      local first, last = math.max(1, 2 - cx), math.min(n, width - cx + 1)
      if first <= last then
        local from, to = cx + first - 1, cx + last - 1
        local function splice(line, part) return line:sub(1, from - 1) .. part:sub(first, last) .. line:sub(to + 1) end
        text[cy], fg[cy], bg[cy] = splice(text[cy], s), splice(fg[cy], f), splice(bg[cy], b)
        if visible then draw_line(cy) end
      end
    end
    cx = cx + n
    if visible then update_cursor() end
  end

  local win = {}

  function win.write(s)
    s = tostring(s)
    put(s, to_blit[text_colour]:rep(#s), to_blit[back_colour]:rep(#s))
  end

  function win.blit(s, f, b)
    if type(s) ~= "string" then error("bad argument #1 (string expected, got " .. type(s) .. ")", 2) end
    if type(f) ~= "string" then error("bad argument #2 (string expected, got " .. type(f) .. ")", 2) end
    if type(b) ~= "string" then error("bad argument #3 (string expected, got " .. type(b) .. ")", 2) end
    if #f ~= #s or #b ~= #s then error("Arguments must be the same length", 2) end
    put(s, f:lower(), b:lower())
  end

  function win.clear()
    for i = 1, height do text[i], fg[i], bg[i] = blank(width) end
    if visible then draw_all(); update_cursor() end
  end

  function win.clearLine()
    if cy >= 1 and cy <= height then
      text[cy], fg[cy], bg[cy] = blank(width)
      if visible then draw_line(cy); update_cursor() end
    end
  end

  function win.getCursorPos() return cx, cy end
  function win.setCursorPos(nx, ny)
    cx, cy = check_number(1, nx), check_number(2, ny)
    if visible then update_cursor() end
  end
  function win.getCursorBlink() return blink end
  function win.setCursorBlink(b)
    blink = not not b
    if visible then update_cursor() end
  end

  function win.isColour() return parent.isColour() end
  win.isColor = win.isColour

  function win.getTextColour() return text_colour end
  function win.setTextColour(c)
    text_colour = check_colour(1, c)
    if visible then parent.setTextColour(c) end
  end
  function win.getBackgroundColour() return back_colour end
  function win.setBackgroundColour(c) back_colour = check_colour(1, c) end
  win.getTextColor, win.setTextColor = win.getTextColour, win.setTextColour
  win.getBackgroundColor, win.setBackgroundColor = win.getBackgroundColour, win.setBackgroundColour

  function win.getPaletteColour(c)
    check_colour(1, c)
    local p = palette[c]
    return p[1], p[2], p[3]
  end
  function win.setPaletteColour(c, r, g, b)
    check_colour(1, c)
    if g == nil and b == nil then r, g, b = colors.unpackRGB(r) end
    palette[c] = { r, g, b }
    if visible then parent.setPaletteColour(c, r, g, b) end
  end
  win.getPaletteColor, win.setPaletteColor = win.getPaletteColour, win.setPaletteColour

  function win.scroll(n)
    n = check_number(1, n)
    if n == 0 then return end
    local nt, nf, nb = {}, {}, {}
    for i = 1, height do
      local src = i + n
      if src >= 1 and src <= height then
        nt[i], nf[i], nb[i] = text[src], fg[src], bg[src]
      else
        nt[i], nf[i], nb[i] = blank(width)
      end
    end
    text, fg, bg = nt, nf, nb
    if visible then draw_all(); update_cursor() end
  end

  function win.getSize() return width, height end

  function win.getLine(line)
    line = check_number(1, line)
    if line < 1 or line > height then error("Line is out of range.", 2) end
    return text[line], fg[line], bg[line]
  end

  function win.setVisible(v)
    v = not not v
    if v ~= visible then
      visible = v
      if visible then win.redraw() end
    end
  end
  function win.isVisible() return visible end

  function win.redraw()
    if visible then
      draw_all()
      update_palette()
      update_cursor()
    end
  end
  function win.restoreCursor()
    if visible then update_cursor() end
  end

  function win.getPosition() return x, y end

  function win.reposition(nx, ny, nw, nh, new_parent)
    x, y = check_number(1, nx), check_number(2, ny)
    if new_parent ~= nil then
      if type(new_parent) ~= "table" then error("bad argument #5 (table expected, got " .. type(new_parent) .. ")", 2) end
      parent = new_parent
    end
    if nw ~= nil or nh ~= nil then
      nw, nh = check_number(3, nw), check_number(4, nh)
      local nt, nf, nb = {}, {}, {}
      local pt, pf, pb = blank(math.max(0, nw - width))
      for i = 1, nh do
        if i <= height then
          if nw <= width then
            nt[i], nf[i], nb[i] = text[i]:sub(1, nw), fg[i]:sub(1, nw), bg[i]:sub(1, nw)
          else
            nt[i], nf[i], nb[i] = text[i] .. pt, fg[i] .. pf, bg[i] .. pb
          end
        else
          nt[i], nf[i], nb[i] = blank(nw)
        end
      end
      text, fg, bg, width, height = nt, nf, nb, nw, nh
    end
    if visible then win.redraw() end
  end

  if visible then win.redraw() end
  return win
end
