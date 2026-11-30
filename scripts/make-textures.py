"""Draw the computer's 16x16 textures (no image library needed): python3 scripts/make-textures.py"""
import struct, zlib, pathlib, sys

def png(path, rows):
    raw = b"".join(b"\0" + bytes(c for px in row for c in px) for row in rows)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 6, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    pathlib.Path(path).write_bytes(data)

CASE = (198, 190, 160, 255)      # beige case
EDGE = (150, 142, 116, 255)
DARK = (110, 104, 84, 255)
SCREEN = (20, 20, 22, 255)
GLOW = (242, 200, 60, 255)       # yellow prompt

def case_face(detail):
    rows = [[CASE] * 16 for _ in range(16)]
    for i in range(16):
        rows[0][i] = rows[15][i] = rows[i][0] = rows[i][15] = EDGE
    detail(rows)
    return rows

def front(rows):
    for y in range(2, 12):
        for x in range(2, 14):
            rows[y][x] = SCREEN
    for x in range(2, 14):
        rows[1][x] = DARK
    # A ">" and a cursor.
    for (x, y) in [(3, 3), (4, 4), (3, 5)]:
        rows[y][x] = GLOW
    for x in range(6, 8):
        rows[5][x] = GLOW
    # Vents and a power light.
    for x in range(3, 9):
        if x % 2 == 1:
            rows[13][x] = DARK
    rows[13][12] = (90, 200, 90, 255)

def side(rows):
    for y in (4, 6, 8, 10):
        for x in range(4, 12):
            rows[y][x] = DARK

def top(rows):
    for x in range(2, 14):
        rows[2][x] = rows[13][x] = DARK

PLATE = (128, 128, 132, 255)
PLATE_EDGE = (88, 88, 92, 255)
RED = (210, 40, 40, 255)

def plate(detail):
    rows = [[PLATE] * 16 for _ in range(16)]
    for i in range(16):
        rows[0][i] = rows[15][i] = rows[i][0] = rows[i][15] = PLATE_EDGE
    detail(rows)
    return rows

def modem_front(rows):
    # A small antenna with a red light at its tip, and a grille.
    for y in range(4, 11):
        rows[y][7] = PLATE_EDGE
    rows[3][7] = RED
    rows[3][6] = rows[3][8] = (150, 30, 30, 255)
    for x in range(4, 12, 2):
        rows[12][x] = PLATE_EDGE

def modem_side(rows):
    for x in range(3, 13):
        rows[8][x] = PLATE_EDGE

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "mod/assets/wasmcraft/textures/block")
out.mkdir(parents=True, exist_ok=True)
png(out / "computer_front.png", case_face(front))
png(out / "computer_side.png", case_face(side))
png(out / "computer_top.png", case_face(top))
SHELL = (86, 140, 72, 255)
SHELL_DARK = (58, 100, 48, 255)

def shell(detail):
    rows = [[SHELL] * 16 for _ in range(16)]
    for i in range(16):
        rows[0][i] = rows[15][i] = rows[i][0] = rows[i][15] = SHELL_DARK
    detail(rows)
    return rows

def turtle_front(rows):
    # A small screen and two eyes.
    for y in range(3, 9):
        for x in range(4, 12):
            rows[y][x] = SCREEN
    rows[5][5] = rows[5][6] = GLOW
    for x in range(4, 12, 2):
        rows[12][x] = SHELL_DARK

def turtle_side(rows):
    for y in (5, 10):
        for x in range(3, 13):
            rows[y][x] = SHELL_DARK

def monitor_front(rows):
    for y in range(1, 15):
        for x in range(1, 15):
            rows[y][x] = SCREEN

# Plain white, tinted per character cell by the monitor renderer.
png(out / "white.png", [[(255, 255, 255, 255)] * 16 for _ in range(16)])
png(out / "monitor_front.png", case_face(monitor_front))
png(out / "monitor_side.png", case_face(lambda rows: None))
def drive_front(rows):
    # A disk slot and a light.
    for x in range(3, 13):
        rows[6][x] = SCREEN
        rows[7][x] = SCREEN
    rows[11][11] = (90, 200, 90, 255)

png(out / "disk_drive_front.png", case_face(drive_front))
png(out / "disk_drive_side.png", case_face(lambda rows: None))

# A floppy disk item: blue body, grey shutter, white label.
BLUE = (60, 90, 190, 255)
CLEAR = (0, 0, 0, 0)
floppy = [[CLEAR] * 16 for _ in range(16)]
for y in range(2, 14):
    for x in range(2, 14):
        floppy[y][x] = BLUE
for y in range(2, 6):
    for x in range(5, 11):
        floppy[y][x] = (170, 170, 175, 255)
for y in range(8, 13):
    for x in range(4, 12):
        floppy[y][x] = (235, 235, 230, 255)
item_out = out.parent / "item"
item_out.mkdir(parents=True, exist_ok=True)
png(item_out / "floppy_disk.png", floppy)
png(out / "turtle_front.png", shell(turtle_front))
png(out / "turtle_side.png", shell(turtle_side))
png(out / "wireless_modem_front.png", plate(modem_front))
png(out / "wireless_modem_side.png", plate(modem_side))
print("wrote", *sorted(p.name for p in out.glob("*.png")))
