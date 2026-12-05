"""Boss art, 32x32 per frame (drawn at 2x = 64x64 on screen), split into four 16x16 sprites.

Same characters as gen_assets.py. The golem uses main set 7 (metal / stone grey).
    Pizza Golem: frame A holds a pizza low, frame B lifts it to throw.
"""

W = H = 32


def blank(w=W, h=H):
    return [["." for _ in range(w)] for _ in range(h)]


def rect(g, x0, y0, x1, y1, c):
    for y in range(max(0, y0), min(len(g), y1 + 1)):
        for x in range(max(0, x0), min(len(g[0]), x1 + 1)):
            g[y][x] = c


def put(g, x, y, c):
    if 0 <= x < len(g[0]) and 0 <= y < len(g):
        g[y][x] = c


def shade(g):
    """Stone: light top edges (W), dark bottom / right edges (m)."""
    out = [r[:] for r in g]
    H, W = len(g), len(g[0])
    for y in range(H):
        for x in range(W):
            if g[y][x] == "M":
                below = g[y + 1][x] if y + 1 < H else "."
                right = g[y][x + 1] if x + 1 < W else "."
                above = g[y - 1][x] if y > 0 else "."
                if below == "." or right == ".":
                    out[y][x] = "m"
                elif above == "." :
                    out[y][x] = "W"
    return out


def blocks(g, x0, y0, x1, y1, rows):
    """Masonry joints (dark lines) on a stone area."""
    for i, y in enumerate(rows):
        for x in range(x0, x1 + 1):
            if g[y][x] == "M":
                g[y][x] = "G"
        # vertical joints, offset every other course
        y_next = rows[i + 1] if i + 1 < len(rows) else y1 + 1
        for x in range(x0 + (3 if i % 2 else 6), x1, 7):
            for yy in range(y + 1, y_next):
                if g[yy][x] == "M":
                    g[yy][x] = "G"


def outline(g):
    out = [r[:] for r in g]
    H, W = len(g), len(g[0])
    for y in range(H):
        for x in range(W):
            if g[y][x] != ".":
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < W and 0 <= ny < H and g[ny][nx] not in ".k":
                    out[y][x] = "k"
                    break
    return out


def pizza(g, cx, cy):
    """A whole pizza, 7x7, centred at (cx, cy)."""
    for dy in range(-3, 4):
        for dx in range(-3, 4):
            d = abs(dx) + abs(dy)
            if d <= 4 and not (abs(dx) == 3 and abs(dy) == 3):
                put(g, cx + dx, cy + dy, "o" if (d >= 4 or abs(dx) == 3 or abs(dy) == 3) else "y")
    for dx, dy in ((-1, -1), (1, 1), (1, -2), (-2, 1)):
        put(g, cx + dx, cy + dy, "r")


def golem(frame):
    g = blank()
    up = frame == 1
    # legs
    rect(g, 10, 25, 14, 30, "M"); rect(g, 17, 25, 21, 30, "M")
    rect(g, 9, 29, 14, 30, "M"); rect(g, 17, 29, 22, 30, "M")
    # torso (wide shoulders, narrower waist), stone blocks
    rect(g, 8, 11, 23, 19, "M")
    rect(g, 9, 20, 22, 25, "M")
    blocks(g, 8, 11, 23, 25, [15, 19, 23])
    # moss on the shoulders
    for x in (8, 9, 10, 21, 22, 23):
        put(g, x, 11, "n")
    put(g, 9, 12, "n"); put(g, 22, 12, "n")
    # glowing core
    rect(g, 14, 16, 17, 18, "o"); rect(g, 15, 17, 16, 17, "y")
    # head
    rect(g, 11, 3, 20, 10, "M")
    rect(g, 12, 2, 19, 2, "M")
    rect(g, 11, 6, 20, 6, "G")                       # heavy brow
    rect(g, 12, 7, 14, 7, "y"); rect(g, 17, 7, 19, 7, "y")   # glowing eyes
    put(g, 13, 7, "o"); put(g, 18, 7, "o")
    rect(g, 13, 9, 18, 9, "G")                        # mouth slit
    # left arm (hanging, big fist), apart from the body
    rect(g, 3, 12, 6, 21, "M")
    rect(g, 2, 21, 7, 25, "M")
    put(g, 4, 16, "G"); put(g, 5, 16, "G"); put(g, 3, 23, "G"); put(g, 6, 23, "G")
    # right arm + pizza
    if not up:
        rect(g, 25, 12, 28, 20, "M")
        rect(g, 24, 20, 29, 23, "M")
        put(g, 26, 16, "G"); put(g, 27, 16, "G")
        pizza(g, 27, 26)
    else:
        rect(g, 25, 8, 28, 15, "M")
        rect(g, 24, 5, 29, 9, "M")
        put(g, 26, 12, "G"); put(g, 27, 12, "G")
        pizza(g, 27, 3)
    return outline(shade(g))


def quads(g):
    """16x16 parts as ASCII art strings, row by row: TL, TR, (middle L, R,) BL, BR."""
    return ["\n".join("".join(g[y][x0:x0 + 16]) for y in range(y0, y0 + 16))
            for y0 in range(0, len(g), 16) for x0 in (0, 16)]


def professor(frame):
    """Prof. Gravity, 32 x 48: a tall lecturer in a long light-grey coat, glasses, grey hair,
    white shirt, dark grey tie, dark brown trousers, brown coat lining; exam papers in his left
    hand, a plain wooden walking cane in his right (frame B: the cane raised).
    Main colour set 7 (metal): M light grey coat, m its folds."""
    g = blank(32, 48)
    up = frame == 1
    # legs and shoes
    rect(g, 11, 39, 14, 45, "B"); rect(g, 17, 39, 20, 45, "B")
    rect(g, 10, 45, 14, 46, "k"); rect(g, 17, 45, 21, 46, "k")
    # long light-grey coat, open at the front over a white shirt and a dark grey tie
    rect(g, 10, 15, 21, 41, "M")
    rect(g, 9, 17, 22, 41, "M")
    rect(g, 13, 15, 18, 28, "W")                      # shirt
    rect(g, 15, 15, 16, 23, "G"); put(g, 15, 24, "G") # tie
    for y in range(15, 29):                           # coat edges along the opening
        put(g, 12, y, "m"); put(g, 19, y, "m")
    for y in range(29, 41):                           # the coat hangs open below the waist: brown lining
        put(g, 15, y, "b"); put(g, 16, y, "b")
    put(g, 14, 40, "b"); put(g, 17, 40, "b")
    rect(g, 10, 33, 12, 33, "m"); rect(g, 19, 33, 21, 33, "m")   # pockets
    put(g, 20, 18, "r"); put(g, 21, 18, "p")          # pens in the breast pocket
    rect(g, 20, 19, 21, 19, "m")
    # neck and head
    rect(g, 14, 13, 17, 14, "s")
    # (no head: the renderer draws the TA's photo face here, see face_rom faces 8 / 9)
    # scarf in KMUTT orange and yellow: wrapped round the collar, one striped end hanging in front
    rect(g, 10, 15, 21, 16, "o")
    for x in range(10, 22, 3):
        put(g, x, 15, "y"); put(g, x + 1, 16, "y")
    for y in range(17, 27):
        rect(g, 17, y, 19, y, "o" if (y // 2) % 2 else "y")
    for x in (17, 19):                                # fringe
        put(g, x, 27, "y")
    # left arm, apart from the coat, holding exam papers
    rect(g, 5, 16, 7, 30, "M"); rect(g, 5, 30, 7, 31, "s")
    rect(g, 1, 28, 6, 35, "W")
    for y in (29, 31, 33):
        rect(g, 2, y, 5, y, "g")
    put(g, 5, 33, "r")                               # a red mark on the top paper
    # right arm and a plain wooden walking cane with a curved handle
    if not up:
        rect(g, 24, 16, 26, 29, "M"); rect(g, 24, 29, 26, 30, "s")
        put(g, 25, 28, "b"); put(g, 26, 27, "b"); put(g, 27, 27, "b"); put(g, 28, 28, "b")   # handle
        rect(g, 28, 29, 28, 45, "b"); put(g, 28, 46, "B")                                     # shaft, tip on the floor
    else:
        rect(g, 24, 7, 26, 17, "M"); rect(g, 24, 5, 26, 6, "s")
        put(g, 25, 4, "b"); put(g, 26, 3, "b"); put(g, 27, 3, "b"); put(g, 28, 4, "b")       # handle in the raised hand
        rect(g, 28, 5, 28, 20, "b"); put(g, 28, 21, "B")                                      # cane lifted up
    return outline(g)


# sprite ids 72-79: golem frame A (72-75: TL TR BL BR), frame B (76-79)
GOLEM_SPRITES = quads(golem(0)) + quads(golem(1))
GOLEM_MAIN = [7] * 8
# sprite ids 80-91: Prof. Deadline frame A (80-85: top L R, middle L R, bottom L R), frame B (86-91)
PROF_SPRITES = quads(professor(0)) + quads(professor(1))
PROF_MAIN = [7] * 12

if __name__ == "__main__":
    for f in (0, 1):
        print("\n".join("".join(r) for r in golem(f)))
        print()
