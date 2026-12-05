#!/usr/bin/env python3
"""Make the boss arena: the meeting room (room 3) with its six tables and chairs taken out.

The floor is a regular grid of square tiles (~75 x 53 px in the 1536x1024 picture, no
perspective), so the cleared rectangle is rebuilt row by row from one clean row of tiles
above the tables: same x, the clean row stretched to the height of each tile row. That keeps
every grid line in place. The edges of the rectangle are feathered into the original.

    python3 tools/make_arena.py   ->  assets/room5_boss_arena.png, docs/arena_check.png
"""
import os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "assets", "room3_meeting_room.png")
OUT = os.path.join(HERE, "..", "assets", "room5_boss_arena.png")
CHECK = os.path.join(HERE, "..", "docs", "arena_check.png")

# tables + chairs + their shadows: floor only around them in this rectangle
X0, X1, Y0, Y1 = 286, 1356, 332, 818
# horizontal grid lines of the floor (tile row starts), measured on a clean column
HLINES = [271, 322, 370, 422, 474, 526, 579, 634, 690, 742, 794, 849]
CLEAN = (271, 322)          # the clean tile row used as the source
FEATHER = 8


def main():
    im = np.asarray(Image.open(SRC).convert("RGB")).astype(float)
    out = im.copy()
    s0, s1 = CLEAN
    for y in range(Y0, Y1):
        k = max(i for i in range(len(HLINES) - 1) if HLINES[i] <= y)
        r0, r1 = HLINES[k], HLINES[k + 1]
        sy = s0 + (y - r0) * (s1 - s0) / (r1 - r0)
        sy0 = int(np.floor(sy)); t = sy - sy0
        row = im[sy0, X0:X1] * (1 - t) + im[min(sy0 + 1, s1 - 1), X0:X1] * t
        # feather the four edges into the original picture
        wy = min(y - Y0, Y1 - 1 - y, FEATHER) / FEATHER
        xs = np.arange(X0, X1)
        wx = np.minimum(np.minimum(xs - X0, X1 - 1 - xs), FEATHER) / FEATHER
        w = np.minimum(wx, wy)[:, None]
        out[y, X0:X1] = row * w + im[y, X0:X1] * (1 - w)
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(OUT)
    a = Image.open(SRC).convert("RGB").resize((768, 512)); b = Image.open(OUT).resize((768, 512))
    c = Image.new("RGB", (1546, 512), "white"); c.paste(a, (0, 0)); c.paste(b, (778, 0)); c.save(CHECK)
    print("wrote", OUT, CHECK)


if __name__ == "__main__":
    main()
