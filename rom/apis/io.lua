-- io: Lua's standard file library, on top of fs handles and the terminal.

-- This file defines io.type, which would hide Lua's own type() from the functions below.
local lua_type = type

local handle_methods = {}
local handle_mt = { __index = handle_methods, __name = "FILE*" }
function handle_mt.__tostring(h)
  if h._closed then return "file (closed)" end
  return "file (" .. tostring(h._handle):gsub("^table: ", "") .. ")"
end

local function wrap(fs_handle, kind)
  return setmetatable({ _handle = fs_handle, _kind = kind, _closed = false }, handle_mt)
end

local function check_open(h)
  if getmetatable(h) ~= handle_mt then error("bad argument #1 (FILE* expected, got " .. lua_type(h) .. ")", 3) end
  if h._closed then error("attempt to use a closed file", 3) end
end

local function number_text(v)
  if lua_type(v) == "number" then return string.format("%.14g", v) end
  return v
end

-- Read one number: skip spaces, then take the longest prefix that looks like a number.
local function read_number(h)
  local text = {}
  local c = h.read(1)
  while c and c:match("%s") do c = h.read(1) end
  while c and c:match("[%w%.%+%-]") and #text < 200 do
    text[#text + 1] = c
    c = h.read(1)
  end
  if c then h.seek("cur", -1) end
  return tonumber(table.concat(text))
end

local function read_one(h, fmt)
  local fsh = h._handle
  if lua_type(fmt) == "number" then
    if fmt <= 0 then
      if not fsh.read then return "" end
      local c = fsh.read(1)
      if c == nil then return nil end
      fsh.seek("cur", -1)
      return ""
    end
    return fsh.read(math.floor(fmt))
  end
  if lua_type(fmt) ~= "string" then error("bad argument (invalid format)", 3) end
  fmt = fmt:gsub("^%*", ""):sub(1, 1)
  if fmt == "l" then return fsh.readLine(false)
  elseif fmt == "L" then return fsh.readLine(true)
  elseif fmt == "a" then return fsh.readAll() or ""
  elseif fmt == "n" then return read_number(fsh)
  end
  error("bad argument (invalid format)", 3)
end

function handle_methods.read(h, ...)
  check_open(h)
  if h._kind ~= "r" then return nil, "file is not readable" end
  local n = select("#", ...)
  if n == 0 then return read_one(h, "l") end
  local out = {}
  for i = 1, n do
    out[i] = read_one(h, (select(i, ...)))
    if out[i] == nil then return unpack(out, 1, i) end
  end
  return unpack(out, 1, n)
end

function handle_methods.lines(h, ...)
  check_open(h)
  local fmts = { n = select("#", ...), ... }
  return function()
    if h._closed then error("file is already closed", 2) end
    if fmts.n == 0 then return h:read("l") end
    return h:read(unpack(fmts, 1, fmts.n))
  end
end

function handle_methods.write(h, ...)
  check_open(h)
  if h._kind ~= "w" then return nil, "file is not writable" end
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    local t = lua_type(v)
    if t ~= "string" and t ~= "number" then
      error(("bad argument #%d to 'write' (string expected, got %s)"):format(i, t), 2)
    end
    h._handle.write(number_text(v))
  end
  return h
end

function handle_methods.flush(h)
  check_open(h)
  if h._handle.flush then h._handle.flush() end
  return h
end

function handle_methods.seek(h, whence, offset)
  check_open(h)
  if not h._handle.seek then return nil, "file is not seekable" end
  return h._handle.seek(whence, offset)
end

function handle_methods.setvbuf(h)
  check_open(h)
  return true
end

function handle_methods.close(h)
  check_open(h)
  if h._std then return nil, "attempt to close standard file" end
  h._handle.close()
  h._closed = true
  return true
end

-- The terminal as files: stdin reads lines with read(), stdout writes with write(), stderr in red.
local function terminal(kind, writer)
  local t = {}
  if kind == "r" then
    local pending = nil
    local function fill()
      if pending == nil then pending = _G.read() .. "\n" end
    end
    function t.readLine(keep)
      fill()
      local line = pending
      pending = nil
      return keep and line or line:sub(1, -2)
    end
    function t.readAll()
      fill()
      local line = pending
      pending = nil
      return line
    end
    local last = ""
    function t.read(n)
      fill()
      local out = pending:sub(1, n)
      pending = pending:sub(n + 1)
      if pending == "" then pending = nil end
      last = out
      return out
    end
    function t.seek(_, offset)
      -- Only the one-character step back that number reading needs.
      if offset == -1 and last ~= "" then
        pending = last:sub(-1) .. (pending or "")
        last = ""
      end
      return 0
    end
  else
    t.write = writer
  end
  t.close = function() end
  local h = wrap(t, kind)
  h._std = true
  return h
end

stdin = terminal("r")
stdout = terminal("w", function(text) _G.write(text) end)
stderr = terminal("w", function(text)
  local colour = term.isColour() and term.getTextColour()
  if colour then term.setTextColour(colors.red) end
  _G.write(text)
  if colour then term.setTextColour(colour) end
end)

local current_in, current_out = stdin, stdout

function open(path, mode)
  if lua_type(path) ~= "string" then error("bad argument #1 (string expected, got " .. lua_type(path) .. ")", 2) end
  mode = mode or "r"
  if lua_type(mode) ~= "string" or not mode:match("^[rwa]%+?b?$") then
    error("bad argument #2 (invalid mode)", 2)
  end
  local fsh, err = fs.open(path, mode)
  if not fsh then return nil, err or (path .. ": No such file") end
  return wrap(fsh, mode:sub(1, 1) == "r" and "r" or "w")
end

function type(obj)
  if getmetatable(obj) ~= handle_mt then return nil end
  return obj._closed and "closed file" or "file"
end

function close(h)
  return (h or current_out):close()
end

function input(file)
  if file ~= nil then
    if lua_type(file) == "string" then
      local h, err = open(file, "r")
      if not h then error(err, 2) end
      current_in = h
    else
      check_open(file)
      current_in = file
    end
  end
  return current_in
end

function output(file)
  if file ~= nil then
    if lua_type(file) == "string" then
      local h, err = open(file, "w")
      if not h then error(err, 2) end
      current_out = h
    else
      check_open(file)
      current_out = file
    end
  end
  return current_out
end

function read(...) return current_in:read(...) end
function write(...) return current_out:write(...) end

function lines(path, ...)
  if path == nil then return current_in:lines(...) end
  local h, err = open(path, "r")
  if not h then error(err, 2) end
  local fmts = { n = select("#", ...), ... }
  return function()
    local values = { n = fmts.n }
    if fmts.n == 0 then values[1] = h:read("l") else values = { h:read(unpack(fmts, 1, fmts.n)) } end
    if values[1] == nil then
      if not h._closed then h:close() end
      return nil
    end
    return unpack(values, 1, math.max(1, fmts.n))
  end
end
