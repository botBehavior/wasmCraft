-- set [name [value]]: list the settings, show one, or change one (saved in /.settings).
local args = { ... }
local function show(name)
  local d = settings.getDetails(name)
  local v = textutils.serialize(d.value, { compact = true })
  if d.changed and d.default ~= nil then v = v .. " (default " .. textutils.serialize(d.default, { compact = true }) .. ")" end
  print(name .. " is " .. v)
  if d.description then print(d.description) end
end
if #args == 0 then
  for _, name in ipairs(settings.getNames()) do
    print(name .. " is " .. textutils.serialize(settings.get(name), { compact = true }))
  end
elseif #args == 1 then
  show(args[1])
else
  local name, text = args[1], table.concat(args, " ", 2)
  local d = settings.getDetails(name)
  local value
  if d.type == "string" then value = text
  elseif text == "true" then value = true
  elseif text == "false" then value = false
  elseif tonumber(text) then value = tonumber(text)
  elseif d.type == nil or d.type == "table" then value = textutils.unserialize(text) or text
  end
  if value == nil then value = text end
  local ok, err = pcall(settings.set, name, value)
  if not ok then printError(err) return end
  settings.save()
  show(name)
end
