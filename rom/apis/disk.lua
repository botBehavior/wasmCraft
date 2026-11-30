-- disk: the disk in a drive beside the computer, by the drive's side or peripheral name.

local function drive(name)
  if type(name) ~= "string" then error("bad argument #1 (string expected, got " .. type(name) .. ")", 3) end
  return peripheral.getType(name) == "drive"
end

function isPresent(name) return drive(name) and peripheral.call(name, "isDiskPresent") end
function hasData(name) return drive(name) and peripheral.call(name, "hasData") end

function getMountPath(name)
  if drive(name) then return peripheral.call(name, "getMountPath") end
  return nil
end

function getLabel(name)
  if drive(name) then return peripheral.call(name, "getDiskLabel") end
  return nil
end

function setLabel(name, label)
  if drive(name) then peripheral.call(name, "setDiskLabel", label) end
end

function getID(name)
  if drive(name) then return peripheral.call(name, "getDiskID") end
  return nil
end

function eject(name)
  if drive(name) then peripheral.call(name, "ejectDisk") end
end

-- Floppies hold files; nothing plays from a disk yet.
function hasAudio(name) drive(name); return false end
function getAudioTitle(name)
  if isPresent(name) then return false end
  return nil
end
function playAudio(name) drive(name) end
function stopAudio(name) drive(name) end
