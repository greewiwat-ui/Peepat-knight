"""Compose the demo-video clips: the simulated VGA picture plus panels that show
what is pressed on the keyboard and the board, and what the board shows.

usage: demo_overlay.py SCENE_DIR FIRST LAST OUT.mp4 SCENE_NO
  SCENE_DIR  sim/demo/<scene> with fNNNNN.ppm frames and log.txt (from sim/tb_demo.v)
  FIRST/LAST frame range (LAST exclusive)
  SCENE_NO   1..11, picks the caption and which panels are highlighted
"""
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H = 1920, 1080
GX, GY, GW, GH = 400, 14, 1120, 840           # game picture (640x480 x 1.75)
BG = (11, 17, 30)
PANEL = (16, 24, 40)
EDGE = (40, 58, 88)
TXT = (150, 180, 220)
P1C = (255, 170, 40)                          # player 1 keys
P2C = (60, 200, 255)                          # player 2 keys
HL = (255, 220, 80)                           # highlight

MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"
def font(n): return ImageFont.truetype(MONO, n)
F10, F12, F14, F16, F20, F28, F40 = font(11), font(12), font(14), font(16), font(20), font(28), font(40)

SCENES = {
    1: ("INTRO", "Peepat Knight on the Nexys A7"),
    2: ("HARDWARE", "Verilog only: no CPU, no frame buffer"),
    3: ("TITLE & CONTROLS", "SW0 players  /  SW1 auto-aim"),
    4: ("MOVE & FIGHT", "WASD  SPACE  E  SHIFT"),
    5: ("CLEARING A ROOM", "doors, drops, treasure"),
    6: ("WEAPONS & LEVELS", "six weapons, three hero levels"),
    7: ("ROOMS", "real places in the CPE department"),
    8: ("TWO PLAYERS", "one keyboard, revive your partner"),
    9: ("BOSSES", "The Ping  /  Pelt  /  CPE Hydra"),
    10: ("PAUSE MENU", "ESC or SW2"),
    11: ("GAME OVER", "score on screen and on the 7-segment"),
}
ROOM_NAMES = ["CPE DEPARTMENT HALL", "LECTURE HALL", "ROOM 1119", "COMMON ROOM",
              "1114 EXPLORATION ROOM", "COMPUTER LAB", "FIELD IN FRONT OF S14"]
WEAPONS = ["ANT GUN", "GOOSE GUN", "MULTIMETER", "POWER SUPPLY", "ORANGE STAFF", "OSCILLOSCOPE"]
BOSSES = [(0, 330, "FLOOR 1: THE PING"), (330, 690, "FLOOR 2: PELT"), (690, 1200, "FLOOR 3: THE CPE HYDRA")]

# ---------------------------------------------------------------- panels
PK = (16, 866, 560, 1066)        # keyboard
PB = (588, 866, 1020, 1066)      # board buttons and switches
PO = (1048, 866, 1520, 1066)     # board outputs
PS = (1548, 866, 1904, 1066)     # scene caption


def panel(d, box, title, hl=False):
    d.rounded_rectangle(box, 10, fill=PANEL, outline=HL if hl else EDGE, width=3 if hl else 2)
    d.text((box[0] + 14, box[1] + 10), title, font=F14, fill=HL if hl else (120, 200, 255))


def key(d, x, y, w, label, sub, on, col):
    fill = col if on else (26, 36, 56)
    d.rounded_rectangle((x, y, x + w, y + 40), 6, fill=fill, outline=(70, 90, 120) if not on else col, width=2)
    tc = (10, 14, 24) if on else (200, 215, 235)
    d.text((x + w / 2, y + 14), label, font=F14, fill=tc, anchor="mm")
    if sub:
        d.text((x + w / 2, y + 31), sub, font=F10, fill=tc if on else (110, 130, 160), anchor="mm")


def draw_keyboard(d, keys, hl):
    panel(d, PK, "PC KEYBOARD  (P1 orange / P2 blue)", hl)
    x0, y0 = PK[0] + 16, PK[1] + 38
    kb = lambda i: bool(keys >> i & 1)
    key(d, x0, y0, 52, "ESC", "PAUSE", kb(7), HL)
    key(d, x0 + 70, y0, 40, "W", "", kb(0), P1C)
    key(d, x0 + 116, y0, 40, "E", "SWAP", kb(5), P1C)
    key(d, x0 + 24, y0 + 48, 40, "A", "", kb(1), P1C)
    key(d, x0 + 70, y0 + 48, 40, "S", "", kb(2), P1C)
    key(d, x0 + 116, y0 + 48, 40, "D", "", kb(3), P1C)
    key(d, x0, y0 + 96, 86, "L-SHIFT", "DASH", kb(6), P1C)
    key(d, x0 + 92, y0 + 96, 160, "SPACE", "FIRE", kb(4), P1C)
    # P2
    x2 = x0 + 290
    key(d, x2 + 48, y0 + 48, 40, "↑", "", kb(8), P2C)
    key(d, x2, y0 + 96, 40, "←", "", kb(10), P2C)
    key(d, x2 + 48, y0 + 96, 40, "↓", "", kb(9), P2C)
    key(d, x2 + 96, y0 + 96, 40, "→", "", kb(11), P2C)
    key(d, x2 + 150, y0, 40, "1", "FIRE", kb(12), P2C)
    key(d, x2 + 150, y0 + 48, 40, "2", "SWAP", kb(13), P2C)
    key(d, x2 + 150, y0 + 96, 40, "3", "DASH", kb(14), P2C)
    d.text((x2 + 4, y0 + 12), "P2", font=F16, fill=P2C)
    d.text((x2 + 140, y0 - 12), "NUMPAD", font=F10, fill=(110, 130, 160))


def draw_board(d, btns, sw, hl):
    panel(d, PB, "NEXYS A7-100T  INPUTS", hl)
    bu, bd, bl, br, bc = [c == "1" for c in btns]
    cx, cy = PB[0] + 96, PB[1] + 112
    for (dx, dy, on, lab) in [(0, -46, bu, "U"), (0, 46, bd, "D"), (-46, 0, bl, "L"), (46, 0, br, "R"), (0, 0, bc, "C")]:
        col = P1C if on else (30, 42, 64)
        d.ellipse((cx + dx - 19, cy + dy - 19, cx + dx + 19, cy + dy + 19), fill=col, outline=(90, 110, 140), width=2)
        d.text((cx + dx, cy + dy), lab, font=F14, fill=(10, 14, 24) if on else (200, 215, 235), anchor="mm")
    d.text((cx, PB[3] - 14), "BUTTONS (P1)", font=F10, fill=(110, 130, 160), anchor="mm")
    sx = PB[0] + 210
    for n, (bit, lab) in enumerate([(0, "2P"), (1, "AIM"), (2, "PAUSE"), (14, "SWAP"), (15, "DASH")]):
        x = sx + n * 42
        on = bool(sw >> bit & 1)
        d.rounded_rectangle((x, PB[1] + 52, x + 26, PB[1] + 132), 5, fill=(22, 30, 48), outline=(90, 110, 140), width=2)
        ky = PB[1] + 58 if on else PB[1] + 96
        d.rounded_rectangle((x + 4, ky, x + 22, ky + 30), 3, fill=HL if on else (150, 160, 180))
        d.text((x + 13, PB[1] + 146), f"SW{bit}", font=F10, fill=HL if on else (170, 185, 210), anchor="mm")
        d.text((x + 13, PB[1] + 162), lab, font=F10, fill=(110, 130, 160), anchor="mm")
    d.text((sx + 92, PB[1] + 40), "ON", font=F10, fill=(110, 130, 160), anchor="mm")


SEG = {0: "abcdef", 1: "bc", 2: "abdeg", 3: "abcdg", 4: "bcfg", 5: "acdfg", 6: "acdefg", 7: "abc",
       8: "abcdefg", 9: "abcdfg", 10: "abcefg", 11: "cdefg", 12: "adef", 13: "bcdeg", 14: "adefg", 15: "aefg"}


def seg_digit(d, x, y, v):
    on = SEG[v]
    s, t = 18, 4      # segment length, thickness
    segs = {"a": (x + t, y, x + t + s, y + t), "g": (x + t, y + s + t, x + t + s, y + s + 2 * t),
            "d": (x + t, y + 2 * s + 2 * t, x + t + s, y + 2 * s + 3 * t),
            "f": (x, y + t, x + t, y + t + s), "b": (x + s + t, y + t, x + s + 2 * t, y + t + s),
            "e": (x, y + s + 2 * t, x + t, y + 2 * s + 2 * t), "c": (x + s + t, y + s + 2 * t, x + s + 2 * t, y + 2 * s + 2 * t)}
    for k, r in segs.items():
        d.rectangle(r, fill=(255, 50, 40) if k in on else (50, 18, 22))


def draw_outputs(d, led, state, clear, score, floor, room, flash, sound, hl):
    panel(d, PO, "NEXYS A7-100T  OUTPUTS", hl in ("out", "seg", "led", "snd"))
    # 7-segment: score, 0, floor, 0, room
    x0, y0 = PO[0] + 18, PO[1] + 40
    hs = hl == "seg"
    d.rounded_rectangle((x0 - 8, y0 - 6, x0 + 8 * 34 + 2, y0 + 58), 6, fill=(20, 8, 10), outline=HL if hs else (60, 30, 34), width=2)
    digs = [score >> 12 & 15, score >> 8 & 15, score >> 4 & 15, score & 15, 0, floor & 15, 0, room & 15]
    for i, v in enumerate(digs):
        seg_digit(d, x0 + i * 34, y0 + 4, v)
    d.text((x0 + 66, y0 + 66), "SCORE", font=F10, fill=(110, 130, 160), anchor="mm")
    d.text((x0 + 218, y0 + 66), "FLOOR / ROOM", font=F10, fill=(110, 130, 160), anchor="mm")
    # LEDs 15..0, left to right like the board
    lx, ly = PO[0] + 18, PO[1] + 128
    hlv = hl == "led"
    if hlv:
        d.rounded_rectangle((lx - 6, ly - 8, lx + 16 * 17 + 2, ly + 34), 5, outline=HL, width=2)
    for i in range(16):
        b = 15 - i
        on = bool(led >> b & 1)
        x = lx + i * 17
        d.rectangle((x, ly, x + 9, ly + 12), fill=(40, 255, 90) if on else (24, 44, 30))
    d.text((lx + 16 * 17 // 2, ly + 24), "LED15 ... LED0   (HP, energy, switches)", font=F10, fill=(110, 130, 160), anchor="mm")
    # RGB LEDs
    rgb = {0: (60, 110, 255), 2: (200, 60, 255)}.get(state, (60, 255, 90) if clear else (255, 50, 50))
    rx = PO[0] + 340
    for n, c in enumerate([rgb, (255, 255, 255) if flash else (40, 44, 52)]):
        x = rx + n * 52
        d.ellipse((x, PO[1] + 48, x + 30, PO[1] + 78), fill=c, outline=(90, 110, 140), width=2)
        d.text((x + 15, PO[1] + 92), f"LED{16 + n}", font=F10, fill=(110, 130, 160), anchor="mm")
    # speaker
    sx, sy = PO[0] + 352, PO[1] + 122
    hsn = hl == "snd"
    d.polygon([(sx, sy + 8), (sx + 10, sy + 8), (sx + 22, sy - 4), (sx + 22, sy + 32), (sx + 10, sy + 20), (sx, sy + 20)],
              fill=HL if (sound or hsn) else (90, 100, 120))
    if sound:
        for r in (12, 22, 32):
            d.arc((sx + 22 - r, sy + 14 - r, sx + 22 + r, sy + 14 + r), -45, 45, fill=HL, width=3)
    d.text((sx + 30, sy + 52), "AUDIO JACK", font=F10, fill=(110, 130, 160), anchor="mm")


def draw_scene(d, no, sub2):
    panel(d, PS, f"SCENE {no:02d} / 11")
    title, sub = SCENES[no]
    d.text((PS[0] + 16, PS[1] + 44), title, font=F28, fill=(240, 245, 255))
    d.text((PS[0] + 16, PS[1] + 90), sub, font=F14, fill=TXT)
    if sub2:
        d.rounded_rectangle((PS[0] + 14, PS[1] + 124, PS[2] - 14, PS[1] + 168), 6, fill=(40, 30, 10), outline=HL, width=2)
        d.text(((PS[0] + PS[2]) / 2, PS[1] + 146), sub2, font=F16, fill=HL, anchor="mm")


def static_bg():
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    # faint grid
    for x in range(0, W, 40):
        d.line((x, 0, x, H), fill=(14, 21, 36))
    for y in range(0, H, 40):
        d.line((0, y, W, y), fill=(14, 21, 36))
    # side texts
    d.text((200, 120), "PEEPAT", font=F40, fill=(255, 200, 60), anchor="mm")
    d.text((200, 168), "KNIGHT", font=F40, fill=(255, 200, 60), anchor="mm")
    d.text((200, 214), "PEEPAT CPE JOURNEY", font=F14, fill=TXT, anchor="mm")
    d.text((200, 270), "GROUP 14  ·  CPE222", font=F16, fill=(200, 215, 235), anchor="mm")
    for i, line in enumerate(["Digilent Nexys A7-100T", "Artix-7 XC7A100T", "Verilog, 25 MHz", "VGA 640x480 @ 60 Hz", "PS/2 keyboard (USB)"]):
        d.text((1720, 140 + i * 34), line, font=F14, fill=TXT, anchor="mm")
    d.text((1720, 100), "HARDWARE", font=F16, fill=(120, 200, 255), anchor="mm")
    return im


HEXV = np.full(256, 0, np.uint8)
for i, c in enumerate(b"0123456789abcdef"):
    HEXV[c] = i
for i, c in enumerate(b"ABCDEF"):
    HEXV[c] = 10 + i


def load_frame(path):
    # $writememh: one 3-digit hex value (RGB 4:4:4) per line, maybe after // comment lines
    raw = open(path, "rb").read()
    lines = [l for l in raw.split(b"\n") if l and not l.startswith(b"//")]
    a = np.frombuffer(b"".join(l[-3:] for l in lines), np.uint8).reshape(-1, 3)
    px = (HEXV[a] * 17).astype(np.uint8)[:640 * 480].reshape(480, 640, 3)
    return Image.fromarray(px, "RGB")


def main():
    sdir, first, last, out, no = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], int(sys.argv[5])
    log = {}
    for line in open(f"{sdir}/log.txt"):
        p = line.split()
        if len(p) >= 16:
            log[int(p[0])] = p
    base = static_bg()
    ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-s", f"{W}x{H}", "-r", "30", "-i", "-",
                           "-vf", "tpad=stop_mode=clone:stop_duration=2",
                           "-c:v", "libx264", "-preset", "veryfast", "-crf", "18", "-pix_fmt", "yuv420p", out],
                          stdin=subprocess.PIPE)
    n = last - first
    for f in range(first, last):
        t = (f - first) / 30.0
        fl = f
        while fl not in log or not os.path.exists(f"{sdir}/f{fl:05d}.hex"):
            fl -= 1                       # the very last frame may be missing: repeat the one before
        p = log[fl]
        keys, btns, sw, led = int(p[1], 16), p[2], int(p[3], 16), int(p[4], 16)
        state, clear, score = int(p[5]), int(p[6]), int(p[7], 16)
        floor, room, flash, sound = int(p[8]), int(p[9]), int(p[10]), int(p[11])
        im = base.copy()
        d = ImageDraw.Draw(im)
        # highlights for the hardware tour
        hl_game = hl_in = False; hl_out = ""
        if no == 2:
            if t < 7: hl_game = True
            elif t < 13: hl_in = True
            elif t < 17: hl_out = "seg"
            elif t < 21: hl_out = "led"
            else: hl_out = "snd"
        if no == 3:
            hl_in = 2 < t < 12
        g = load_frame(f"{sdir}/f{fl:05d}.hex")
        g = g.resize((GW, GH), Image.NEAREST)
        d.rounded_rectangle((GX - 8, GY - 8 + 0, GX + GW + 8, GY + GH + 8), 10, fill=(8, 12, 22),
                            outline=HL if hl_game else EDGE, width=4 if hl_game else 2)
        im.paste(g, (GX, GY))
        draw_keyboard(d, keys, hl_in)
        draw_board(d, btns, sw, hl_in)
        draw_outputs(d, led, state, clear, score, floor, room, flash, sound, hl_out)
        sub2 = ""
        if no == 7:
            sub2 = ROOM_NAMES[min(6, (f - first) * 7 // n)]
        if no == 6:
            k = (f - first) // 108
            sub2 = WEAPONS[k] if k < 6 else "LEVEL UP: SHOP JACKET"
        if no == 9:
            for a, b, name in BOSSES:
                if a <= f < b: sub2 = name
        draw_scene(d, no, sub2)
        ff.stdin.write(im.tobytes())
    ff.stdin.close()
    ff.wait()


if __name__ == "__main__":
    main()
