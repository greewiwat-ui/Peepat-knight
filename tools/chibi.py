# Chibi student hero for Peepat Knight: 32x32, big head (rows 0-19), small body
# (rows 20-31). Used by gen_assets.py; run this file alone for a preview picture.
# Colours: k outline, B hair, s skin, W white, g light grey, G dark grey,
#          M/m main (per outfit), y yellow, o orange, r red, b brown
def blank():
    return [["."] * 32 for _ in range(32)]

def put(g, x, y, c):
    if 0 <= x < 32 and 0 <= y < 32:
        g[y][x] = c

def head():
    g = blank()
    cx, cy = 15.5, 10.0
    # face (skin), a wide round shape
    for y in range(32):
        for x in range(32):
            if ((x - cx) / 10.6) ** 2 + ((y - 11.2) / 8.6) ** 2 <= 1.0:
                g[y][x] = "s"
    # ears
    for y in (11, 12, 13):
        put(g, 4, y, "s"); put(g, 27, y, "s")
    # hair: a big cap over the top and sides
    def hair_line(x):
        # lowest hair pixel row for column x: curtain fringe parted a little
        # right of centre, longer at the sides
        d = abs(x - 16.5)
        if d < 1.0:   return 6            # the parting shows a bit of forehead
        if d < 4.0:   return 8 + int(d > 2.5)
        if d < 7.5:   return 10
        if d < 9.5:   return 10
        if d < 10.5:  return 12
        return 14
    for y in range(32):
        for x in range(32):
            inside = ((x - cx) / 12.2) ** 2 + ((y - 9.6) / 9.8) ** 2 <= 1.0
            if inside and y <= hair_line(x):
                g[y][x] = "B"
    # messy tufts on top
    for x, y in ((10, 0), (11, 0), (14, 0), (19, 0), (20, 0), (22, 1)):
        put(g, x, y, "B")
    # hair highlights
    for x, y in ((9, 3), (10, 3), (11, 2), (21, 3), (22, 3)):
        put(g, x, y, "G")
    # strands of the fringe
    for x, y in ((13, 8), (19, 8), (12, 9), (20, 9)):
        put(g, x, y, "B")
    # eyebrows
    for x in (10, 11, 12):  put(g, x, 11, "B")
    for x in (19, 20, 21):  put(g, x, 11, "B")
    # eyes: dark, a white glint
    for ex in (10, 19):
        for dx in range(3):
            put(g, ex + dx, 13, "k"); put(g, ex + dx, 14, "k")
        put(g, ex + 1, 13, "W")
    # nose and mouth (calm face)
    put(g, 15, 16, "b"); put(g, 16, 16, "b")
    for x in (14, 15, 16, 17): put(g, x, 18, "B")
    # cheeks
    put(g, 8, 16, "o"); put(g, 23, 16, "o")
    return g

def outline(g):
    out = [r[:] for r in g]
    for y in range(32):
        for x in range(32):
            if g[y][x] == ".":
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if 0 <= x + dx < 32 and 0 <= y + dy < 32 and g[y + dy][x + dx] != ".":
                        out[y][x] = "k"
    return out

def rect(g, x0, y0, x1, y1, c):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(g, x, y, c)

def body(outfit, frame):
    # body in rows 16-31 (the photo head sits on top of it in the game)
    g = blank()
    top = 16
    if outfit == 0:                       # student: white shirt, navy tie, black trousers
        rect(g, 10, top, 21, top + 8, "W")
        rect(g, 21, top + 1, 21, top + 8, "g")                                  # shade
        rect(g, 8, top, 9, top + 4, "W"); rect(g, 22, top, 23, top + 4, "W")    # short sleeves
        rect(g, 8, top + 5, 9, top + 6, "s"); rect(g, 22, top + 5, 23, top + 6, "s")  # hands
        rect(g, 15, top + 2, 16, top + 6, "M"); rect(g, 14, top + 4, 17, top + 6, "M")  # tie
        put(g, 15, top + 7, "m"); put(g, 16, top + 7, "m")
        rect(g, 10, top + 9, 21, top + 9, "k"); put(g, 15, top + 9, "y"); put(g, 16, top + 9, "y")  # belt
        legs, y0 = "G", top + 10
    elif outfit == 1:                     # department shop jacket over a white shirt
        rect(g, 9, top, 22, top + 10, "M")
        rect(g, 14, top, 17, top + 10, "W")                                     # open front, shirt
        for y in range(top, top + 4):                                           # collar / lapels
            put(g, 13, y, "m"); put(g, 18, y, "m")
        rect(g, 7, top, 8, top + 4, "M"); rect(g, 23, top, 24, top + 4, "M")    # short sleeves
        rect(g, 7, top + 5, 8, top + 6, "s"); rect(g, 23, top + 5, 24, top + 6, "s")
        put(g, 11, top + 2, "y"); put(g, 11, top + 3, "y"); put(g, 10, top + 3, "y")   # department badge
        rect(g, 10, top + 6, 12, top + 7, "m"); rect(g, 19, top + 6, 21, top + 7, "m")  # pockets
        legs, y0 = "G", top + 11
    else:                                 # red graduation gown with yellow and black trim
        rect(g, 8, top, 23, 29, "M")
        rect(g, 21, top + 1, 23, 29, "m")
        rect(g, 14, top, 17, 29, "W")                                           # white uniform inside
        for y in range(top, 30):
            put(g, 12, y, "y"); put(g, 13, y, "k"); put(g, 18, y, "k"); put(g, 19, y, "y")
        rect(g, 6, top + 1, 7, top + 7, "M"); rect(g, 24, top + 1, 25, top + 7, "M")   # wide sleeves
        rect(g, 6, top + 7, 7, top + 7, "y"); rect(g, 24, top + 7, 25, top + 7, "y")   # cuffs
        put(g, 6, top + 8, "s"); put(g, 7, top + 8, "s"); put(g, 24, top + 8, "s"); put(g, 25, top + 8, "s")
        for yy in (top + 2, top + 5, top + 8):                                  # buttons
            put(g, 15, yy, "y"); put(g, 16, yy, "y")
        legs, y0 = "W", 30
    # neck in shadow under the chin (the photo head overlaps the top row)
    rect(g, 14, top, 17, top + 1, "b"); put(g, 15, top + 2, "b"); put(g, 16, top + 2, "b")
    # legs and shoes, two walking frames
    lx = (11, 17) if frame == 0 else (10, 18)
    for i, x in enumerate(lx):
        for y in range(y0, 30):
            put(g, x, y, legs); put(g, x + 1, y, legs); put(g, x + 2, y, legs)
        put(g, x, 30, "k"); put(g, x + 1, 30, "k"); put(g, x + 2, 30, "k"); put(g, x + 3 if i else x - 1, 30, "k")
    return g

def compose(outfit, frame, with_head=True):
    h = head() if with_head else blank(); b = body(outfit, frame)
    g = blank()
    for y in range(32):
        for x in range(32):
            if b[y][x] != ".": g[y][x] = b[y][x]
    for y in range(32):
        for x in range(32):
            if h[y][x] != ".": g[y][x] = h[y][x]        # head in front of the collar
    return outline(g)

MAINS = {0: (0x236, 0x124), 1: (0x69B, 0x357), 2: (0xE33, 0x922)}
if __name__ == "__main__":
    from PIL import Image
    FIX = {"k": 0x112, "W": 0xFFF, "s": 0xFDB, "g": 0xBBC, "G": 0x667, "r": 0xE33, "o": 0xF92,
           "y": 0xFE5, "b": 0x853, "B": 0x321, "n": 0x5D5}
    c12 = lambda v: ((v >> 8) * 17, ((v >> 4) & 15) * 17, (v & 15) * 17)
    S = 8
    img = Image.new("RGB", (6 * 34 * S, 34 * S), (90, 80, 70)); px = img.load()
    n = 0
    for o in range(3):
        for f in range(2):
            g = compose(o, f)
            for y in range(32):
                for x in range(32):
                    ch = g[y][x]
                    if ch == ".": continue
                    v = MAINS[o][0] if ch == "M" else MAINS[o][1] if ch == "m" else FIX[ch]
                    for dy in range(S):
                        for dx in range(S): px[(n * 34 + 1 + x) * S + dx, (1 + y) * S + dy] = c12(v)
            n += 1
    img.save("hero_preview.png")
    print("wrote hero_preview.png")
