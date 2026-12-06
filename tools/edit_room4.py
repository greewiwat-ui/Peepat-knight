#!/usr/bin/env python3
"""Make room for a walkway behind the big table of the Common Room picture.

    python3 tools/edit_room4.py

Input : assets/room4_club_room_original.png  (the picture as drawn)
Output: assets/room4_club_room.png           (the picture the game uses)
        docs/room4_edit_check.png            before / after, zoomed, for checking

Only the table group moves: the table, the things on it and the chairs round
it (with their shadows). It is cut out along its own outline (inside a hand-
drawn polygon, every pixel that is not plain floor), squashed vertically by
about 12 % and put back with its front where it was, so a strip of floor opens
up behind it. Everything else in the room stays exactly as drawn. Where the
group used to be, plain floor is filled in, with a soft shadow under the things
against the back wall and a dark outline where their bottom edge was hidden.
"""
import os
import numpy as np
import cv2
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# outline round the table group (image pixels, 1448 x 1086); generous on the
# floor side because plain floor inside it is left alone anyway
GROUP_POLY = [
    (600, 404), (895, 404),
    (958, 415), (958, 494), (1010, 494), (1012, 575), (1058, 585), (1058, 812),
    (965, 812), (965, 952), (540, 952), (540, 802), (468, 802), (468, 580),
    (500, 500), (545, 420),
]
# the table itself (top and front): always part of the group, whatever the colour
TABLE_POLY = [(596, 403), (890, 403), (966, 760), (966, 948), (542, 948), (542, 760)]
# small things at the foot of the pile behind the table that the table used to
# hide half of; they are removed (floor) rather than left cut in half
CLEAR_POLY = [(673, 362), (814, 362), (814, 408), (645, 408), (645, 391), (673, 391)]
# the floor tiles, measured on the picture: vertical lines all point to one
# vanishing point above the picture (given by where they cross row 960), and
# the horizontal lines (row centres) get a little further apart going down
TILE_VP = (632.0, -948.0)
TILE_X960 = [116, 211, 305, 396, 490, 581.5, 670, 764, 865.5, 955, 1048, 1145, 1240]
TILE_ROWS = [356, 394, 430.5, 467.5, 505, 543, 583, 625.5, 666, 710, 757, 807.5, 860.5, 910.5, 963.5]
TOP, BOTTOM = 404, 952     # rows of the group (its top is the table's back edge)
NEW_TOP = 470              # the group's top row after the move (front stays at BOTTOM)


def floor_mask(rgb):
    """Plain floor: light beige tiles and their slightly darker grid lines."""
    lab = cv2.cvtColor(rgb, cv2.COLOR_RGB2LAB).astype(np.int16)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    return (L > 175) & (L < 236) & (a > 120) & (a < 140) & (b > 132) & (b < 152)


def main():
    src = np.array(Image.open(os.path.join(ROOT, "assets", "room4_club_room_original.png")).convert("RGB"))
    H, W = src.shape[:2]

    poly = np.zeros((H, W), np.uint8)
    cv2.fillPoly(poly, [np.array(GROUP_POLY, np.int32)], 1)
    floor = floor_mask(src)
    table = np.zeros((H, W), np.uint8)
    cv2.fillPoly(table, [np.array(TABLE_POLY, np.int32)], 1)
    group = ((poly == 1) & ~floor) | (table == 1)
    # take in the soft light edge round the chairs and the table too (2 px)
    group = cv2.dilate(group.astype(np.uint8), np.ones((5, 5), np.uint8)).astype(bool) & (poly == 1)
    # close tiny holes (highlights inside chairs that look like floor)
    group = cv2.morphologyEx(group.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8)).astype(bool) & (poly == 1)

    clr = np.zeros((H, W), np.uint8)
    cv2.fillPoly(clr, [np.array(CLEAR_POLY, np.int32)], 1)
    clr = clr.astype(bool)
    hole = group | clr                              # removed: the group, and the half-hidden bits

    # 1) clean plate: the group removed, plain floor in its place. Each pixel is
    #    blended from the nearest real floor to its left and right in the same
    #    row, so the local shading and the horizontal tile lines carry on.
    out = src.copy()
    ys, xs = np.nonzero(hole)
    ref = floor & ~hole
    for y in range(min(TOP, min(p[1] for p in CLEAR_POLY)), BOTTOM + 1):
        row = np.nonzero(hole[y])[0]
        if len(row) == 0:
            continue
        okx = np.nonzero(ref[y])[0]
        for x in row:
            # nearest real floor on the left and on the right in this row, blended
            i = np.searchsorted(okx, x)
            l = okx[i - 1] if i > 0 else None
            r = okx[i] if i < len(okx) else None
            if l is not None and r is not None:
                t = (x - l) / max(1, r - l)
                c = src[y, max(0, l - 3):l + 1].mean(0) * (1 - t) + src[y, r:r + 4].mean(0) * t
            else:
                k = l if l is not None else r
                c = src[y, k]
            out[y, x] = c
    # smooth the fill a little so single odd pixels at its edges do not streak
    # the cleared bits behind the table: same floor as just below them, column by column
    yb = max(p[1] for p in CLEAR_POLY) + 3
    below = out[yb:yb + 6].astype(np.float32).mean(0)
    cy, cx = np.nonzero(clr)
    out[cy, cx] = below[cx].astype(np.uint8)
    blur = cv2.GaussianBlur(out, (0, 0), 1.2)
    out[hole] = blur[hole]
    # vertical tile lines: every TILE_W px in this part of the floor, slightly darker

    # 2) the group, squashed between NEW_TOP and BOTTOM
    nh = BOTTOM - NEW_TOP
    grp_rgb = cv2.resize(src[TOP:BOTTOM], (W, nh), interpolation=cv2.INTER_AREA)
    grp_msk = cv2.resize(group[TOP:BOTTOM].astype(np.uint8) * 255, (W, nh), interpolation=cv2.INTER_AREA) > 127
    region = out[NEW_TOP:BOTTOM]
    region[grp_msk] = grp_rgb[grp_msk]
    new_group = np.zeros((H, W), bool)
    new_group[NEW_TOP:BOTTOM] = grp_msk

    # 3) the floor that is now visible where the group was
    revealed = hole & ~new_group
    # tile grid on it: wash out whatever lines the fill picked up, then draw the
    # lines where the tiles of the surrounding floor say they are
    # (smoothed over floor only, so nothing dark next to it bleeds in)
    flr = (hole | (floor_mask(out) & ~new_group)).astype(np.float32)
    num = cv2.GaussianBlur(out.astype(np.float32) * flr[..., None], (0, 0), sigmaX=2, sigmaY=7)
    den = cv2.GaussianBlur(flr, (0, 0), sigmaX=2, sigmaY=7)[..., None]
    smooth = num / np.maximum(den, 1e-3)
    ry, rx = np.nonzero(revealed)
    base = smooth[ry, rx]
    vx, vy = TILE_VP
    scale = (ry - vy) / (960.0 - vy)
    xl = vx + (np.array(TILE_X960)[None, :] - vx) * scale[:, None]       # line x at each pixel's row
    dv = np.abs(rx[:, None] - xl).min(1)
    dh = np.abs(ry[:, None] - np.array(TILE_ROWS)[None, :]).min(1)
    d = np.minimum(dv, dh)
    k = np.where(d <= 2.5, 0.955, np.where(d <= 3.5, 0.978, 1.0))
    out[ry, rx] = np.clip(base * k[:, None], 0, 255).astype(np.uint8)
    objects = ~floor & ~hole                       # everything else in the room, as drawn
    # dark outline along the bottom edge of things that the group used to hide
    below_obj = np.zeros((H, W), bool)
    below_obj[1:] = objects[:-1]
    edge = revealed & below_obj
    # only along the table's old back edge and the top of the cleared bits
    keep = np.zeros((H, W), bool)
    keep[TOP:TOP + 6] = True
    ctop = min(p[1] for p in CLEAR_POLY)
    keep[ctop:ctop + 3] = True
    edge &= keep
    # drop outline bits too short to be the bottom of anything (specks)
    n, lab, st, _ = cv2.connectedComponentsWithStats(edge.astype(np.uint8), connectivity=8)
    for i in range(1, n):
        if st[i, cv2.CC_STAT_AREA] < 10:
            edge[lab == i] = False
    edge2 = np.zeros((H, W), bool)
    edge2[1:] = edge[:-1]
    out[edge | (edge2 & revealed)] = (38, 38, 54)
    # soft shadow on the new floor right under those things
    dist = cv2.distanceTransform((~objects).astype(np.uint8), cv2.DIST_L2, 3)
    shade = np.clip(0.90 + 0.10 * dist / 16.0, 0.90, 1.0)
    rv = revealed & ~(edge | (edge2 & revealed))
    out[rv] = (out[rv].astype(np.float32) * shade[rv][:, None]).astype(np.uint8)

    Image.fromarray(out).save(os.path.join(ROOT, "assets", "room4_club_room.png"))

    # before / after check, zoomed on the table
    box = (380, 300, 1110, 1000)
    a = Image.fromarray(src).crop(box)
    b = Image.fromarray(out).crop(box)
    chk = Image.new("RGB", (a.width * 2 + 10, a.height), (255, 255, 255))
    chk.paste(a, (0, 0)); chk.paste(b, (a.width + 10, 0))
    chk.save(os.path.join(ROOT, "docs", "room4_edit_check.png"))
    print("wrote assets/room4_club_room.png, docs/room4_edit_check.png")


if __name__ == "__main__":
    main()
