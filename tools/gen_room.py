#!/usr/bin/env python3
"""Turn drawn room pictures into game data for Peepat Knight.

    python3 tools/gen_room.py

Inputs : assets/room1_classroom.png, assets/room2_lecture_hall.png, assets/room3_meeting_room.png,
         assets/room4_club_room.png
Outputs: src/rooms_bg.mem       every picture, 320x240 pixels, 5 bits each, one after the other
         src/rooms_layout.v     each picture's 32-colour palette + its solid map
         docs/roomN_layout.png  preview: the picture as the game shows it, solid cells tinted red

Each picture is squeezed to 4:3, reduced to 320x240 and 32 colours, and shown at 2x
(640x480). The top 32 px are covered by the HUD.

Collision is a grid of 8x8-pixel cells (80 x 60). A knight's hitbox is the area
from 4 to 27 px inside his 32x32 sprite, checked at head, middle and feet. A
gap between two solid lines must therefore be at least 24 px (3 cells) tall
for a knight to walk through it; 5-6 cells is comfortable.

Mark only the TOP edge of furniture as solid: the knight can then stand in
front of a table or chairs and overlap them, which looks right for this
camera angle (sprites are always drawn on top of the picture).

Every picture room has one doorway at the bottom centre, (x 304-335, y 464-479).
"""
import os
from PIL import Image
import numpy as np
import cv2

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
W, H = 80, 60                    # collision cells of 8 px
NCOL = 32                        # colours per picture (5 bits per pixel)


# --------------------------------------------------------------------------
# Room 1 (floor 1, room 1): classroom. Solid map drawn by hand in 16 px tiles.
# --------------------------------------------------------------------------
ROOM1_TILES = """
########################################
########################################
########################################
########################################
########################################
########################################
########################################
########################################
#########........######.......##########
#########........######.......##########
#####............................#######
####.............................#######
##....#####.....####.......####..#######
#.....#####.....####.......####........#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
####...................................#
####.......#######..........######.....#
#..........#######..........######.....#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#################......#################
#################......#################
###################..###################
""".strip("\n").split("\n")


def room1_layout():
    assert len(ROOM1_TILES) == 30 and all(len(r) == 40 for r in ROOM1_TILES)
    return [[ROOM1_TILES[cy // 2][cx // 2] == "#" for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 2 (floor 1, room 2): lecture hall with 4 rows of long benches on each
# side of a centre aisle. Built from shapes in screen pixels (640 x 480).
# --------------------------------------------------------------------------
def room2_layout():
    def solid_at(x, y):
        # floor outline: back wall at y = 144, side walls slant out until y = 282,
        # front wall at y = 430, doorway in the front wall at x 280..360
        if y < 144:
            return True
        if y < 282:
            t = (y - 144) / (282 - 144)
            left, right = 54 - 38 * t, 586 + 38 * t
        else:
            left, right = 16, 624
        if x < left or x > right:
            return True
        if y >= 430 and not (280 <= x <= 360):
            return True
        # lecturer's desk and bin against the back wall
        if 126 <= x <= 196 and y < 156:
            return True
        if 56 <= x <= 78 and y < 152:
            return True
        # benches: only their top edge (one 8 px line) is solid, so the
        # gaps between rows of chairs can be walked through
        for top in (164, 216, 268, 320):
            if top <= y < top + 8 and (78 <= x <= 273 or 368 <= x <= 563):
                return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 3: room 1119 with two groups of three long tables. Only the table
# tops are solid: the chairs between two tables are left free, so there is a
# 40 px gap between the rows to walk through (a knight needs 24 px). The
# knight is drawn over the chairs while he walks there. Screen pixels (640 x 480).
# --------------------------------------------------------------------------
def room3_layout(tables=True):
    def solid_at(x, y):
        # back wall with cabinets, side walls slanting out, front wall at y = 440
        if y < 104:
            return True
        t = min(1.0, max(0.0, (y - 104) / (440 - 104)))
        left, right = 60 - 42 * t, 598 + 26 * t
        if x < left or x > right:
            return True
        if y >= 440 and not (280 <= x <= 360):
            return True
        # lecturer's desk and bins on the left, equipment rack on the right
        if 44 <= x <= 90 and 160 <= y <= 270:
            return True
        if 52 <= x <= 84 and y < 152:
            return True
        if x < 44 and 300 <= y <= 392:
            return True
        if x > 584 and 140 <= y <= 424:
            return True
        # the three table tops of each group; the chair rows between them are free
        if tables:
            for top in (176, 248, 320):
                if top <= y < top + 32 and (126 <= x <= 304 or 374 <= x <= 556):
                    return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 4: Common Room / store room. A long table with chairs in the middle,
# stacked boxes, a cabinet and a Christmas tree on the left, boxes and a
# whiteboard on the right, a sofa bottom-left. Screen pixels (640 x 480).
# Free floor: a loop all round the table (over the chairs, and the floor
# behind it), in front of the boxes on both sides, and the corner on the right.
# The picture was edited for this (tools/edit_room4.py): the table group is
# squashed a little and moved forward (its top is now at y 208 on screen),
# and the strip behind it is tiled floor.
# --------------------------------------------------------------------------
def room4_layout():
    # Only the big pieces are solid, and only their back part, so heroes can
    # walk over the chairs and stand in front of the boxes, sofa and table.
    def solid_at(x, y):
        if y < 168:                                   # back wall, back door, shelves
            return True
        if x < 18 or x > 628:
            return True
        if y >= 442 and not (272 <= x <= 367):        # front wall, doorway
            return True
        if x < 166 and y < 236:                       # stacked boxes on the left (back part)
            return True
        if 146 <= x <= 360 and y < 176:               # cabinet, Christmas tree, bags
            return True
        if 418 <= x <= 468 and y < 176:               # small cabinet on the right
            return True
        if x >= 458 and y < 262:                      # boxes on the right (back part)
            return True
        if x > 566 and y <= 380:                      # whiteboard and the wall behind it
            return True
        if x > 600 and 362 <= y <= 437:               # bin
            return True
        if x < 100 and y >= 318:                      # sofa (seat and arms)
            return True
        # the big table (moved forward in the picture so there is floor behind it);
        # the chairs are free, so heroes can walk all the way round the table
        if 486 <= x <= 548 and 344 <= y <= 414:       # the office chair on its own (bottom right)
            return True
        if 246 <= x <= 422 and 212 <= y < 386:
            return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 6: the field in front of building S14 at night, a concert stage (SNGU)
# at the back, white tents on both sides, fences, trees in the bottom corners.
# Almost all of it is open grass. Screen pixels (640 x 480).
# --------------------------------------------------------------------------
def room6_layout():
    def solid_at(x, y):
        if y < 158:                                   # fence line, building, floodlights
            return True
        if 236 <= x <= 402 and y < 182:               # the stage and its front speakers
            return True
        if (82 <= x <= 130 or 570 <= x <= 620) and y < 172:   # tents
            return True
        if 40 <= x <= 82 and y < 172:                 # van
            return True
        if y < 215 and x < 45 - 0.6 * (y - 160):      # left fence, slanting
            return True
        if y < 215 and x > 602 + 0.45 * (y - 160):    # right fence, slanting
            return True
        if x < 14 or x > 626 or y > 460:              # frame
            return True
        # trees in the bottom corners (heroes may overlap their tops a little)
        if (x < 45 and y >= 372) or (x < 132 and y >= 412) or (x <= 190 and y >= 416):
            return True
        if (x >= 596 and y >= 372) or (x >= 548 and y >= 408) or (x >= 416 and y >= 418):
            return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 7: room 1114. Three groups of two tables with chairs, a row of chairs
# along the left wall, the lecturer's desk and a whiteboard on the right, a
# blue notice board bottom-right, one more table bottom-left. Only the table
# tops are solid, so heroes walk between the chairs. Picture is 1280 x 960:
# solid_at works in picture pixels (2 per screen pixel).
# --------------------------------------------------------------------------
def room7_layout():
    def solid_at(x, y):
        xi, yi = 2 * x, 2 * y
        if yi < 322:                                          # back wall, windows
            return True
        if xi < 44:                                           # left wall
            return True
        if yi < 590 and xi < 248 - (yi - 300) * 125 / 280:    # the row of chairs along the left wall
            return True
        if xi > 1075 + (yi - 320) * 1.03 or xi > 1240:        # right wall with the whiteboard
            return True
        if 990 <= xi <= 1232 and 352 <= yi <= 560:            # lecturer's desk, computer, printer
            return True
        if 1160 <= xi and 470 <= yi <= 805:                   # blue notice board
            return True
        # table tops (two tables per group, the lower one a little to the side)
        if (300 <= xi <= 392 and 368 <= yi <= 456) or (280 <= xi <= 372 and 456 <= yi <= 548):
            return True
        if 602 <= xi <= 690 and 362 <= yi <= 552:
            return True
        if (870 <= xi <= 962 and 368 <= yi <= 456) or (902 <= xi <= 1000 and 456 <= yi <= 548):
            return True
        if 132 <= xi <= 250 and 656 <= yi <= 816:             # table bottom-left
            return True
        if yi >= 884 and not (528 <= xi <= 752):              # front wall, doorway notch
            return True
        if yi >= 916:
            return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


# --------------------------------------------------------------------------
# Room 8: computer lab. Twelve paired desks in three columns of four, four
# single desks along the window wall on the right, the lecturer's desk, a
# printer and a bin at the back, one desk with a laptop at the front.
# Only the desk tops are solid (heroes walk over the chairs and between the
# rows). Picture is 1280 x 960: solid_at works in picture pixels.
# --------------------------------------------------------------------------
def room8_layout():
    rows = [  # (top, bottom, (left, right) of the left / middle / right desk)
        (365, 395, ((270, 390), (522, 652), (775, 900))),
        (443, 473, ((245, 380), (520, 655), (790, 918))),
        (525, 555, ((222, 370), (517, 662), (810, 945))),
        (628, 658, ((200, 355), (512, 672), (840, 995))),
    ]
    wall_desks = [(985, 365, 1058, 395), (1030, 437, 1120, 467), (1088, 520, 1178, 550), (1133, 618, 1218, 648)]

    def solid_at(x, y):
        xi, yi = 2 * x, 2 * y
        if yi < 300:                                          # back wall, whiteboard
            return True
        if 460 <= xi <= 676 and yi < 352:                     # lecturer's desk
            return True
        if 312 <= xi <= 388 and yi < 334:                     # printer
            return True
        if 806 <= xi <= 852 and yi < 326:                     # bin
            return True
        if xi < 210 - (yi - 300) * 175 / 580:                 # left wall
            return True
        if xi > 975 + (yi - 300) * 270 / 460 or xi > 1240:    # window wall on the right
            return True
        for top, bot, cols in rows:
            if top <= yi <= bot and any(l <= xi <= r for l, r in cols):
                return True
        for l, t, r, b in wall_desks:
            if l <= xi <= r and t <= yi <= b:
                return True
        if 497 <= xi <= 710 and 748 <= yi <= 800:             # front desk with the laptop
            return True
        if yi >= 884 and not (500 <= xi <= 750):              # front wall, doorway notch
            return True
        if yi >= 916:
            return True
        return False
    return [[solid_at(cx * 8 + 4, cy * 8 + 4) for cx in range(W)] for cy in range(H)]


ROOMS = [
    ("room1_classroom.png",    room1_layout),
    ("room2_lecture_hall.png", room2_layout),
    ("room3_meeting_room.png", room3_layout),
    ("room4_club_room.png",    room4_layout),
    # 5: the boss arena -- room 1119 with its tables taken out (tools/make_arena.py)
    ("room5_boss_arena.png",   lambda: room3_layout(tables=False)),
    ("room6_outdoor_field.png", room6_layout),
    ("room7_seminar_room.png",  room7_layout),
    ("room8_computer_lab.png",  room8_layout),
]


def door_free(lay):
    # the doorway cells at the bottom centre are always floor (the game draws the door there)
    for cy in range(56, 60):
        for cx in range(36, 44):          # x 288-351, as wide as the door the game draws
            lay[cy][cx] = False
    return lay


def main():
    all_idx, pals, lays = [], [], []
    for n, (fname, make_layout) in enumerate(ROOMS, 1):
        src = Image.open(os.path.join(ROOT, "assets", fname)).convert("RGB")
        small = src.resize((320, 240), Image.LANCZOS)
        # 32 colours per picture, chosen by k-means in Lab colour space
        lab = cv2.cvtColor(np.array(small), cv2.COLOR_RGB2LAB).reshape(-1, 3).astype(np.float32)
        cv2.setRNGSeed(1)
        crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 50, 0.3)
        _, lbl, cen = cv2.kmeans(lab, NCOL, None, crit, 4, cv2.KMEANS_PP_CENTERS)
        rgb = cv2.cvtColor(cen.reshape(1, -1, 3).astype(np.uint8), cv2.COLOR_LAB2RGB).reshape(-1, 3)
        pal12 = [((int(r) + 8) // 17, (int(g) + 8) // 17, (int(b) + 8) // 17) for r, g, b in rgb]
        idx = [int(v) for v in lbl.flatten()]
        lay = door_free(make_layout())
        all_idx += idx; pals.append(pal12); lays.append(lay)

        prev = Image.new("RGB", (640, 480)); pp = prev.load()
        for y in range(480):
            for x in range(640):
                r, g, b = pal12[idx[(y // 2) * 320 + x // 2]]
                c = (r * 17, g * 17, b * 17)
                if lay[y // 8][x // 8]:
                    c = ((c[0] + 255) // 2, c[1] // 2, c[2] // 2)
                if x % 16 == 0 or y % 16 == 0:
                    c = tuple(v * 3 // 4 for v in c)
                pp[x, y] = c
        prev.save(os.path.join(ROOT, "docs", f"room{n}_layout.png"))

    with open(os.path.join(ROOT, "src", "rooms_bg.mem"), "w") as f:
        f.write("// AUTO-GENERATED by tools/gen_room.py: %d pictures of 320x240 palette indices (5 bits)\n" % len(ROOMS))
        f.write("".join(f"{v:02X}\n" for v in all_idx))

    o = ["// AUTO-GENERATED by tools/gen_room.py -- do not edit by hand.",
         "// Picture rooms: pic 1 = CPE department hall, 2 = lecture hall, 3 = 1119 Digital Classroom, 4 = Common Room, 5 = boss arena, 6 = field in front of S14, 7 = 1114 Exploration Room, 8 = computer lab.",
         "",
         "// the 32 colours of each picture",
         "module rooms_palette (",
         "    input  wire [3:0]  pic,",
         "    input  wire [4:0]  idx,",
         "    output reg  [11:0] rgb",
         ");",
         "    always @* begin",
         "        case ({pic, idx})"]
    for n, pal12 in enumerate(pals, 1):
        for i, (r, g, b) in enumerate(pal12):
            o.append(f"            9'h{(n << 5) | i:03X}: rgb = 12'h{r:X}{g:X}{b:X};")
    o += ["            default: rgb = 12'h000;", "        endcase", "    end", "endmodule", "",
          "// solid = 1 where a knight, enemy or bullet cannot go. Cells are 8 x 8 px (80 x 60).",
          "module rooms_layout (",
          "    input  wire [3:0] pic,",
          "    input  wire [6:0] cx,      // 0..79",
          "    input  wire [5:0] cy,      // 0..59",
          "    output wire       solid",
          ");",
          "    reg [79:0] row;            // bit n = cell column n",
          "    always @* begin",
          "        case ({pic, cy})"]
    for n, lay in enumerate(lays, 1):
        for y, r in enumerate(lay):
            v = sum(1 << x for x, b in enumerate(r) if b)
            txt = "".join("#" if b else "." for b in r)
            o.append(f"            10'h{(n << 6) | y:03X}: row = 80'h{v:020X};   // {txt}")
    o += ["            default: row = {80{1'b1}};",
          "        endcase", "    end",
          "    assign solid = (cx >= 7'd80) ? 1'b1 : row[cx];",
          "endmodule"]
    with open(os.path.join(ROOT, "src", "rooms_layout.v"), "w") as f:
        f.write("\n".join(o) + "\n")
    print("wrote src/rooms_bg.mem, src/rooms_layout.v, docs/room*_layout.png")


if __name__ == "__main__":
    main()
