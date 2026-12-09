"""Demo-video clip that walks through the block diagram, in the same look as demo_overlay.py.

usage: demo_blockdiagram.py OUT.mp4 [--still T OUT.png]
"""
import subprocess, sys, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

W, H, FPS = 1920, 1080, 30
BG, PANEL, EDGE, TXT = (11, 17, 30), (16, 24, 40), (40, 58, 88), (150, 180, 220)
HL, BLUE, DIM = (255, 220, 80), (120, 200, 255), (70, 90, 120)
MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"
def font(n): return ImageFont.truetype(MONO, n)
F12, F14, F16, F18, F20, F24, F30, F40 = (font(n) for n in (12, 14, 16, 18, 20, 24, 30, 40))

# ------------------------------------------------------------------ layout
XA, XB, XC, XD, XE, XF = (40, 295), (360, 600), (650, 890), (950, 1250), (1320, 1590), (1665, 1885)
R1, R2, R3, R4 = 200, 340, 480, 700
BH = 90
def box(col, yc, h=BH): return (col[0], yc - h // 2, col[1], yc + h // 2)
B = {
    "kb":   (box(XA, R1), "USB keyboard", "PIC24 -> PS/2"),
    "btn":  (box(XA, R2), "Buttons", "BTNU/D/L/R/C"),
    "sw":   (box(XA, R3), "Switches", "SW0 SW1 SW2 SW14 SW15"),
    "clk":  (box(XA, R4), "100 MHz clock", "CPU_RESETN"),
    "ps2":  (box(XB, R1), "ps2_keyboard", "scan codes -> keys"),
    "deb":  (box(XB, R2), "debouncer x5", "10 ms stable"),
    "cg":   (box(XB, R4), "clk_gen", "MMCM -> 25 MHz"),
    "menu": (box(XC, R1), "pause_menu", "ESC menu"),
    "mux":  (box(XC, R2), "input_mux", "P1 / P2 commands"),
    "rng":  (box(XC, R3), "lfsr", "random numbers"),
    "sync": (box(XC, R4), "vga_sync", "640x480 @ 60 Hz"),
    "core": ((XD[0], R1 - 45, XD[1], R3 + 45), "game_core", ""),
    "led":  (box(XE, R1), "led_ctrl", "HP, energy, state"),
    "aud":  (box(XE, R2), "audio_pwm", "sound effects"),
    "seg":  (box(XE, R3), "seg7_driver", "score, floor, room"),
    "rend": ((XE[0], R4 - 60, XE[1], R4 + 60), "vga_renderer", ""),
    "leds": (box(XF, R1), "LEDs", "RGB LED16/17"),
    "jack": (box(XF, R2), "Audio jack", "PWM sound"),
    "s7":   (box(XF, R3), "7-segment", "8 digits"),
    "vga":  (box(XF, R4), "VGA monitor", "RGB 4:4:4"),
}
BOARD = {"kb", "btn", "sw", "clk", "leds", "jack", "s7", "vga"}
def L(k, dy=0): b = B[k][0]; return (b[0], (b[1] + b[3]) // 2 + dy)
def Rt(k, dy=0): b = B[k][0]; return (b[2], (b[1] + b[3]) // 2 + dy)
# arrows: (src, dst, points, label)
A = [
    ("kb", "ps2", [Rt("kb"), L("ps2")], ""),
    ("btn", "deb", [Rt("btn"), L("deb")], ""),
    ("sw", "mux", [Rt("sw"), (622, R3), (622, R2 + 25), L("mux", 25)], ""),
    ("clk", "cg", [Rt("clk"), L("cg")], ""),
    ("ps2", "menu", [Rt("ps2"), L("menu")], "ESC"),
    ("ps2", "mux", [Rt("ps2", 25), L("mux", -25)], ""),
    ("deb", "mux", [Rt("deb"), L("mux")], ""),
    ("deb", "menu", [Rt("deb", -25), L("menu", 25)], ""),
    ("cg", "sync", [Rt("cg"), L("sync")], "25 MHz"),
    ("menu", "core", [Rt("menu"), (XD[0], R1)], "pause"),
    ("mux", "core", [Rt("mux"), (XD[0], R2)], "commands"),
    ("rng", "core", [Rt("rng"), (XD[0], R3)], ""),
    ("sync", "core", [Rt("sync", -20), (1040, R4 - 20), (1040, R3 + 45)], "frame tick"),
    ("sync", "rend", [Rt("sync", 20), L("rend", 20)], "x, y"),
    ("core", "rend", [(1180, R3 + 45), (1180, R4 - 20), L("rend", -20)], "game state"),
    ("core", "led", [(XD[1], R1), L("led")], ""),
    ("core", "aud", [(XD[1], R2), L("aud")], "events"),
    ("core", "seg", [(XD[1], R3), L("seg")], "score"),
    ("led", "leds", [Rt("led"), L("leds")], ""),
    ("aud", "jack", [Rt("aud"), L("jack")], ""),
    ("seg", "s7", [Rt("seg"), L("s7")], ""),
    ("rend", "vga", [Rt("rend"), L("vga")], "RGB, HS/VS"),
]
PHASES = ["SPAWN", "PLAYER", "PBUL", "ENEMY", "BOSS", "EBUL", "ITEM", "FX", "ROOM"]
STAGES = ["Q", "P", "A", "B"]

# ------------------------------------------------------------------ script (seconds)
ALL = set(B)
STEPS = [
    (0, 4, "BLOCK DIAGRAM", "The whole game is one digital circuit on the Nexys A7: no CPU, no software.", ALL, False),
    (4, 12, "1  INPUTS", "Keyboard -> PS/2 scan codes, 5 debounced buttons and the switches become each player's commands.",
     {"kb", "btn", "sw", "ps2", "deb", "mux", "menu"}, False),
    (12, 18, "2  CLOCK AND VGA TIMING", "MMCM turns 100 MHz into 25 MHz. vga_sync counts x, y and sends a frame tick 60 times a second.",
     {"clk", "cg", "sync"}, False),
    (18, 28, "3  GAME ENGINE", "game_core: FSM TITLE -> PLAY -> GAME OVER. On every frame tick it updates the game, one phase at a time.",
     {"core", "rng"}, False),
    (28, 36, "4  RENDERER", "No frame buffer: each pixel is computed while the beam draws it, in a 4-stage pipeline with ROMs and block RAM.",
     {"rend", "vga"}, False),
    (36, 42, "5  OTHER OUTPUTS", "Game events play sounds; score and room go to the 7-segment; HP and energy go to the LEDs.",
     {"led", "aud", "seg", "leds", "jack", "s7"}, False),
    (42, 45, "ALL IN PARALLEL", "Every block runs at the same time on every 25 MHz clock.", ALL, True),
]
DUR = 45
DOTS = True


def step_at(t):
    for s in STEPS:
        if s[0] <= t < s[1]:
            return s
    return STEPS[-1]


ARROWS_LIT = [
    set(),
    {("kb", "ps2"), ("btn", "deb"), ("sw", "mux"), ("ps2", "menu"), ("ps2", "mux"), ("deb", "mux"), ("deb", "menu"),
     ("menu", "core"), ("mux", "core")},
    {("clk", "cg"), ("cg", "sync"), ("sync", "core"), ("sync", "rend")},
    {("menu", "core"), ("mux", "core"), ("rng", "core"), ("sync", "core")},
    {("core", "rend"), ("sync", "rend"), ("rend", "vga")},
    {("core", "led"), ("core", "aud"), ("core", "seg"), ("led", "leds"), ("aud", "jack"), ("seg", "s7")},
    None,
]


def arrow_on(a, t):
    for i, s in enumerate(STEPS):
        if s[0] <= t < s[1]:
            return ARROWS_LIT[i] is None or (a[0], a[1]) in ARROWS_LIT[i]
    return True


def poly_len(pts):
    return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def point_at(pts, s):
    for i in range(len(pts) - 1):
        seg = math.dist(pts[i], pts[i + 1])
        if s <= seg:
            f = s / seg if seg else 0
            return (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * f, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * f)
        s -= seg
    return pts[-1]


def draw_arrow(d, pts, col, w):
    d.line(pts, fill=col, width=w, joint="curve")
    (x0, y0), (x1, y1) = pts[-2], pts[-1]
    ang = math.atan2(y1 - y0, x1 - x0)
    a1, a2 = ang + 2.7, ang - 2.7
    d.polygon([(x1, y1), (x1 + 14 * math.cos(a1), y1 + 14 * math.sin(a1)), (x1 + 14 * math.cos(a2), y1 + 14 * math.sin(a2))], fill=col)


def background():
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    for x in range(0, W, 40):
        d.line((x, 0, x, H), fill=(14, 21, 36))
    for y in range(0, H, 40):
        d.line((0, y, W, y), fill=(14, 21, 36))
    d.text((40, 44), "BLOCK DIAGRAM", font=F40, fill=(255, 200, 60), anchor="lm")
    d.text((1880, 44), "PEEPAT KNIGHT  ·  GROUP 12  ·  CPE222", font=F18, fill=(200, 215, 235), anchor="rm")
    # group frames
    for (x0, x1, label) in ((20, 315, "BOARD INPUTS"), (335, 1615, "FPGA  ·  ARTIX-7 XC7A100T"), (1640, 1905, "BOARD OUTPUTS")):
        d.rounded_rectangle((x0, 98, x1, 790), 14, outline=EDGE, width=2, fill=(13, 20, 35))
        d.text((x0 + 14, 112), label, font=F14, fill=BLUE)
    return im


def frame(t, base):
    im = base.copy()
    d = ImageDraw.Draw(im)
    t0, t1, title, cap, lit, final = step_at(t)
    intro = t < 4
    # arrows
    for a in A:
        on = intro or arrow_on(a, t)
        col = HL if (on and not intro) else ((110, 130, 165) if intro else (38, 52, 78))
        draw_arrow(d, a[2], col, 3 if on and not intro else 2)
        if a[3]:
            (x0, y0), (x1, y1) = a[2][-2], a[2][-1]
            mx, my = (a[2][0][0] + a[2][1][0]) / 2, (a[2][0][1] + a[2][1][1]) / 2
            if a[3] == "frame tick":
                mx, my = a[2][1][0], (a[2][1][1] + a[2][2][1]) / 2
            if a[3] == "game state":
                mx, my = a[2][0][0], (a[2][0][1] + a[2][1][1]) / 2
            if a[3] in ("frame tick", "game state"):
                d.text((mx + 10, my), a[3], font=F12, fill=HL if on and not intro else TXT, anchor="lm")
            else:
                d.text((mx, my - 13), a[3], font=F12, fill=HL if on and not intro else TXT, anchor="mm")
        if on and not intro and DOTS:
            n = poly_len(a[2])
            for k in range(3):
                s = ((t * 220) + k * n / 3) % n
                x, y = point_at(a[2], s)
                d.ellipse((x - 5, y - 5, x + 5, y + 5), fill=(255, 245, 200))
    # boxes
    for k, (bx, name, sub) in B.items():
        on = k in lit and not intro
        fill = (40, 34, 14) if on else ((22, 30, 48) if k in BOARD else PANEL)
        edge = HL if on else ((80, 100, 130) if intro or final else (46, 62, 92))
        d.rounded_rectangle(bx, 10, fill=fill, outline=edge, width=4 if on else 2)
        tc = (255, 240, 200) if on else ((215, 225, 240) if (intro or final) else (120, 140, 170))
        cx = (bx[0] + bx[2]) / 2
        if k == "core":
            d.text((cx, bx[1] + 30), name, font=F24, fill=tc, anchor="mm")
            d.text((cx, bx[1] + 58), "once per frame", font=F14, fill=TXT, anchor="mm")
            # phases
            act = int((t - 18) / 10 * 9 * 2) % 9 if 18 <= t < 28 else -1
            for i, ph in enumerate(PHASES):
                px, py = bx[0] + 24 + (i % 3) * 88, bx[1] + 92 + (i // 3) * 44
                pon = i == act
                d.rounded_rectangle((px, py, px + 80, py + 34), 6, fill=HL if pon else (26, 36, 56),
                                    outline=HL if pon else (60, 80, 110), width=2)
                d.text((px + 40, py + 17), ph, font=F14, fill=(10, 14, 24) if pon else (190, 205, 225), anchor="mm")
            d.text((cx, bx[3] - 26), "TITLE -> PLAY -> GAME OVER", font=F14, fill=HL if 20 <= t < 28 else TXT, anchor="mm")
        elif k == "rend":
            d.text((cx, bx[1] + 24), name, font=F20, fill=tc, anchor="mm")
            act = int((t - 28) * 3) % 4 if 30 <= t < 36 else -1
            for i, s in enumerate(STAGES):
                px, py = bx[0] + 30 + i * 56, bx[1] + 48
                pon = i == act
                d.rounded_rectangle((px, py, px + 44, py + 30), 6, fill=HL if pon else (26, 36, 56),
                                    outline=HL if pon else (60, 80, 110), width=2)
                d.text((px + 22, py + 15), s, font=F16, fill=(10, 14, 24) if pon else (190, 205, 225), anchor="mm")
                if i < 3:
                    d.text((px + 50, py + 15), ">", font=F14, fill=TXT, anchor="mm")
            d.text((cx, bx[3] - 18), "ROMs + room block RAM", font=F12, fill=TXT, anchor="mm")
        else:
            d.text((cx, bx[1] + 32), name, font=F20, fill=tc, anchor="mm")
            d.text((cx, bx[1] + 62), sub, font=F14, fill=(200, 190, 140) if on else TXT, anchor="mm")
    # caption panel
    d.rounded_rectangle((20, 820, 1900, 1060), 12, fill=PANEL, outline=HL if not intro else EDGE, width=3)
    d.text((50, 868), title, font=F40, fill=(240, 245, 255), anchor="lm")
    d.text((50, 940), cap, font=F24, fill=TXT, anchor="lm")
    # step dots
    for i in range(1, 6):
        on = STEPS[i][0] <= t < STEPS[i][1]
        done = t >= STEPS[i][1]
        x = 1640 + (i - 1) * 50
        d.ellipse((x - 14, 868 - 14, x + 14, 868 + 14), fill=HL if on else ((90, 110, 140) if done else (30, 42, 64)),
                  outline=HL if on else EDGE, width=2)
        d.text((x, 868), str(i), font=F16, fill=(10, 14, 24) if on or done else TXT, anchor="mm")
    # progress bar for the step
    p = (t - t0) / (t1 - t0)
    d.rectangle((50, 1010, 50 + int(1800 * p), 1018), fill=HL)
    d.rectangle((50 + int(1800 * p), 1010, 1850, 1018), fill=(30, 42, 64))
    # fade in
    if t < 0.6:
        im = Image.blend(Image.new("RGB", (W, H), BG), im, t / 0.6)
    return im


def main():
    base = background()
    if sys.argv[1] == "--clean":                       # one still of the whole diagram, for slides / report
        global DOTS
        DOTS = False
        frame(43.5, base).crop((0, 0, W, 805)).save(sys.argv[2])
        return
    if len(sys.argv) > 2 and sys.argv[1] == "--still":
        for i, t in enumerate(sys.argv[2:-1]):
            frame(float(t), base).save(sys.argv[-1].replace(".png", f"_{i}.png"))
        return
    out = sys.argv[1]
    tmp = out[:-4] + ".tmp.mp4"
    ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
                           "-f", "lavfi", "-i", "anullsrc=r=48000:cl=mono",
                           "-vf", "tpad=stop_mode=clone:stop_duration=2", "-shortest",
                           "-c:v", "libx264", "-preset", "veryfast", "-crf", "18", "-pix_fmt", "yuv420p",
                           "-c:a", "aac", "-b:a", "160k", tmp], stdin=subprocess.PIPE)
    for f in range(DUR * FPS):
        ff.stdin.write(np.asarray(frame(f / FPS, base)).tobytes())
    ff.stdin.close()
    if ff.wait() == 0:
        import os
        os.replace(tmp, out)


if __name__ == "__main__":
    main()
