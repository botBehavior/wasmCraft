-- wasm <file.wasm>: run a WebAssembly program in place of this OS. It comes back when the program ends.
local args = { ... }
if #args < 1 then
  print("Usage: wasm <file.wasm>")
  print("Try: wasm /rom/examples/hello.wasm")
  return
end
local path = shell.resolve(args[1])
if not fs.exists(path) and fs.exists(path .. ".wasm") then path = path .. ".wasm" end
if not fs.exists(path) or fs.isDir(path) then
  printError("No such program")
  return
end
os.exec(path)
