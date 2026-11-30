-- paintutils: pixels, lines, boxes and images drawn with background colours on the current terminal.
-- An image is a list of rows, each a list of colours (0 for a transparent pixel); in a file, each
-- character is a colour's blit digit and a space is transparent.

local function check_colour(i, c)
  if c == nil then return nil end
  if type(c) ~= "number" then error(("bad argument #%d (number expected, got %s)"):format(i, type(c)), 3) end
  return c
end

function parseImage(text)
  if type(text) ~= "string" then error("bad argument #1 (string expected, got " .. type(text) .. ")", 2) end
  local image = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local row = {}
    for i = 1, #line do
      row[i] = colors.fromBlit(line:sub(i, i)) or 0
    end
    image[#image + 1] = row
  end
  if image[#image] and #image[#image] == 0 and text:sub(-1) == "\n" then image[#image] = nil end
  return image
end

function loadImage(path)
  if type(path) ~= "string" then error("bad argument #1 (string expected, got " .. type(path) .. ")", 2) end
  local h = fs.open(path, "r")
  if not h then return nil end
  local text = h.readAll()
  h.close()
  return parseImage(text)
end

function drawPixel(x, y, colour)
  if type(x) ~= "number" or type(y) ~= "number" then error("bad arguments (numbers expected)", 2) end
  check_colour(3, colour)
  if colour then term.setBackgroundColour(colour) end
  term.setCursorPos(math.floor(x), math.floor(y))
  term.write(" ")
end

function drawLine(x1, y1, x2, y2, colour)
  check_colour(5, colour)
  x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
  if colour then term.setBackgroundColour(colour) end
  local dx, dy = math.abs(x2 - x1), -math.abs(y2 - y1)
  local sx, sy = x1 < x2 and 1 or -1, y1 < y2 and 1 or -1
  local err = dx + dy
  while true do
    term.setCursorPos(x1, y1)
    term.write(" ")
    if x1 == x2 and y1 == y2 then break end
    local e2 = 2 * err
    if e2 >= dy then err = err + dy; x1 = x1 + sx end
    if e2 <= dx then err = err + dx; y1 = y1 + sy end
  end
end

local function bounds(x1, y1, x2, y2)
  x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
  return math.min(x1, x2), math.min(y1, y2), math.max(x1, x2), math.max(y1, y2)
end

function drawBox(x1, y1, x2, y2, colour)
  check_colour(5, colour)
  local l, t, r, b = bounds(x1, y1, x2, y2)
  if colour then term.setBackgroundColour(colour) end
  local row = (" "):rep(r - l + 1)
  term.setCursorPos(l, t); term.write(row)
  if b > t then term.setCursorPos(l, b); term.write(row) end
  for y = t + 1, b - 1 do
    term.setCursorPos(l, y); term.write(" ")
    if r > l then term.setCursorPos(r, y); term.write(" ") end
  end
end

function drawFilledBox(x1, y1, x2, y2, colour)
  check_colour(5, colour)
  local l, t, r, b = bounds(x1, y1, x2, y2)
  if colour then term.setBackgroundColour(colour) end
  local row = (" "):rep(r - l + 1)
  for y = t, b do
    term.setCursorPos(l, y)
    term.write(row)
  end
end

function drawImage(image, x, y)
  if type(image) ~= "table" then error("bad argument #1 (table expected, got " .. type(image) .. ")", 2) end
  x, y = math.floor(x), math.floor(y)
  for dy, row in ipairs(image) do
    for dx, colour in pairs(row) do
      if type(dx) == "number" and colour and colour > 0 then
        term.setBackgroundColour(colour)
        term.setCursorPos(x + dx - 1, y + dy - 1)
        term.write(" ")
      end
    end
  end
end
