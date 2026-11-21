#!/usr/bin/env python3
"""Draw extra doorways into the room pictures (side walls), in the style of the
doorway at the bottom: the floor carries on out through the wall to the edge
of the picture, with the wall's frame (dark line + blue-grey band) turning
along both sides of the opening.

    python3 tools/add_doors.py

Inputs : assets/roomN_*_original.png      Outputs: assets/roomN_*.png
         docs/doors_check.png             the new doorways, zoomed
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# picture -> list of (side, first row, last row) in picture pixels
DOORS = {
    "room1_classroom":    [("E", 590, 710), ("W", 840, 945)],
    "room2_lecture_hall": [("E", 650, 770), ("W", 650, 770)],
    "room3_meeting_room": [("W", 832, 936)],
}


def is_floor(px):
    r, g, b = int(px[0]), int(px[1]), int(px[2])
    return (r + g + b) > 300 and b < r + 10           # brown planks or beige tiles, not the blue frame


def frame_edge(a, y, side):
    """x of the first floor pixel next to the frame, coming in from the side."""
    W = a.shape[1]
    xs = range(W - 1, -1, -1) if side == "E" else range(W)
    seen_frame = False
    for x in xs:
        if not is_floor(a[y, x]):
            seen_frame = True
        elif seen_frame:
            return x
    raise ValueError("no floor found")


def add_door(a, side, y0, y1):
    H, W = a.shape[:2]
    src = a.copy()
    ym = (y0 + y1) // 2
    xf = frame_edge(src, ym, side)                     # floor column just inside the wall
    # the frame as seen going out from the floor (line, band, outside)
    prof = src[ym, xf + 1:W] if side == "E" else src[ym, xf - 1::-1]
    depth = len(prof)
    # 1) floor carries on out to the edge: copy the floor just inside, shifted out
    # (taken from a little further in, so the dark edge pixels next to the
    #  wall are not copied out into the opening)
    gap = 3
    for y in range(y0, y1 + 1):
        if side == "E":
            a[y, xf - gap:W] = src[y, xf - gap - (W - xf + gap) - gap:xf - gap - gap]
        else:
            a[y, 0:xf + gap] = src[y, xf + 2 * gap:2 * xf + 3 * gap]
    # 2) the frame along the top and the bottom of the opening, from the wall out
    n = min(depth, 16)
    xr = range(xf + 1 - 2, W) if side == "E" else range(0, xf + 2)
    for k in range(n):
        for x in xr:
            a[y0 - 1 - k, x] = prof[k]                  # above the opening, going up
            a[y1 + 1 + k, x] = prof[k]                  # below the opening, going down
    return xf


def main():
    for name, doors in DOORS.items():
        a = np.array(Image.open(os.path.join(ROOT, "assets", name + "_original.png")).convert("RGB"))
        for side, y0, y1 in doors:
            xf = add_door(a, side, y0, y1)
            print(f"{name}: {side} doorway rows {y0}-{y1}, wall at x {xf}")
        Image.fromarray(a).save(os.path.join(ROOT, "assets", name + ".png"))
    # check picture: every new doorway, zoomed 2x
    tiles = []
    for name, doors in DOORS.items():
        im = Image.open(os.path.join(ROOT, "assets", name + ".png"))
        for side, y0, y1 in doors:
            x0 = im.width - 160 if side == "E" else 0
            tiles.append(im.crop((x0, y0 - 60, x0 + 160, y1 + 60)).resize((320, (y1 - y0 + 120) * 2), Image.NEAREST))
    w = sum(t.width + 10 for t in tiles); h = max(t.height for t in tiles)
    chk = Image.new("RGB", (w, h), (255, 255, 255))
    x = 0
    for t in tiles:
        chk.paste(t, (x, 0)); x += t.width + 10
    chk.save(os.path.join(ROOT, "docs", "doors_check.png"))


if __name__ == "__main__":
    main()
