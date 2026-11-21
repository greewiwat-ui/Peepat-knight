#!/usr/bin/env python3
"""Make room for a walkway behind the big table of the club room picture.

    python3 tools/edit_room4.py

Input : assets/room4_club_room_original.png  (the picture as drawn)
Output: assets/room4_club_room.png           (the picture the game uses)

The table with its chairs is squashed vertically by about 13 % and moved
forward (its front stays where it was); the strip behind it is filled with
floor copied from the open floor on the left of the room.
"""
import os
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def main():
    im = Image.open(os.path.join(ROOT, "assets", "room4_club_room_original.png")).convert("RGB")
    Y0s, Y1, NY0, FY0 = 405, 945, 472, 392      # group from y 405 (table top) -> starts at 472; floor from 392
    X0, X1 = 465, 1030                          # table + chairs, left of the boxes on the right

    def ny(y):
        return NY0 + (y - Y0s) * (Y1 - NY0) / (Y1 - Y0s)

    out = im.copy()
    patch = im.crop((250, 615, 460, 615 + (NY0 - FY0) + 16))      # clean open floor
    for x in range(X0, X1, 210):
        w = min(210, X1 - x)
        out.paste(patch.crop((0, 0, w, patch.height)), (x, FY0))
    # a soft shadow on the new floor right under the things against the back wall,
    # and where the new floor meets the old one at the sides
    import numpy as np
    a = np.array(out).astype(np.float32)
    for y in range(FY0, NY0):
        k = min(1.0, 0.78 + 0.22 * (y - FY0) / 26.0)
        a[y, X0:X1] *= k
    for x in range(X0, X0 + 14):
        a[FY0:NY0, x] *= 0.94 + 0.06 * (x - X0) / 14.0
    out = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    grp = im.crop((X0, Y0s, X1, Y1)).resize((X1 - X0, Y1 - NY0), Image.LANCZOS)
    out.paste(grp, (X0, NY0))
    out.paste(patch.crop((0, 40, 40, 64)), (X0, NY0))              # bottom of a box behind the group
    SY0 = 655                                                      # right chairs reach x 1030-1048
    out.paste(im.crop((1030, SY0, 1048, Y1)).resize((18, Y1 - int(ny(SY0))), Image.LANCZOS), (1030, int(ny(SY0))))
    out.paste(patch.crop((0, 0, 18, int(ny(SY0)) - 650)), (1030, 650))
    out.save(os.path.join(ROOT, "assets", "room4_club_room.png"))
    print("wrote assets/room4_club_room.png")


if __name__ == "__main__":
    main()
