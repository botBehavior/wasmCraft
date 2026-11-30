"""Pin every crate the mod shares with the game to the game's version (the launcher refuses a lock
whose shared packages differ from the game's): python3 scripts/align-lock.py <game Cargo.lock> [mod dir]"""
import re, subprocess, sys, pathlib
from collections import defaultdict

def packages(path):
    text = pathlib.Path(path).read_text()
    out = defaultdict(set)
    for block in text.split("[[package]]")[1:]:
        name = re.search(r'^name = "([^"]+)"', block, re.M)
        ver = re.search(r'^version = "([^"]+)"', block, re.M)
        src = re.search(r'^source = "registry', block, re.M)
        if name and ver and src:
            out[name.group(1)].add(ver.group(1))
    return out

game_lock, mod_dir = sys.argv[1], pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else ".")
game = packages(game_lock)
changed = 0
for _ in range(10):
    ours = packages(mod_dir / "Cargo.lock")
    todo = []
    for name, versions in ours.items():
        for v in versions:
            if name in game and v not in game[name]:
                major = v.split(".")[0] if not v.startswith("0.") else ".".join(v.split(".")[:2])
                same = [g for g in game[name] if (g.split(".")[0] if not g.startswith("0.") else ".".join(g.split(".")[:2])) == major]
                if same:
                    todo.append((name, v, sorted(same)[-1]))
    if not todo:
        break
    for name, v, g in todo:
        r = subprocess.run(["cargo", "update", "-p", f"{name}@{v}", "--precise", g], cwd=mod_dir, capture_output=True, text=True)
        print(f"{name} {v} -> {g}" + ("" if r.returncode == 0 else f"  (failed: {r.stderr.strip().splitlines()[-1]})"))
        changed += r.returncode == 0
print(f"aligned {changed} packages")
