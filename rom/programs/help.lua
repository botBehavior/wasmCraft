-- help [topic]: read the help pages in /rom/help.
local args = { ... }
local topic = args[1] or "intro"
if topic == "index" then
  local topics = {}
  for _, f in ipairs(fs.list("rom/help")) do topics[#topics + 1] = (f:gsub("%.txt$", "")) end
  textutils.tabulate(topics)
  return
end
-- An alias (ls, cp, rm...) has its program's page.
topic = shell.aliases()[topic] or topic
local path = "rom/help/" .. topic .. ".txt"
if not fs.exists(path) then
  print("No help available")
  return
end
local h = fs.open(path, "r")
local text = h.readAll()
h.close()
textutils.pagedPrint(text)
