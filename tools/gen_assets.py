#!/usr/bin/env python3
"""Generate the sprite and font ROMs for Silicon Knight.

Edit the ASCII art below, then run:
    python3 tools/gen_assets.py
It rewrites src/sprite_rom.v and src/font_rom.v.

Sprite legend (2 bits per pixel):
    .  0  transparent
    M  1  main colour (depends on the player / enemy type)
    D  2  dark outline
    L  3  light highlight
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "src")

SPRITES = {
    # 0: knight (player), facing right. Mirrored in hardware when facing left.
    0: """
.....DDDDD......
....DLLMMMD.....
...DMMMMMMMD....
...DMMDDDDDD....
...DMMDLLLLD....
...DMMDDDDDD....
....DMMMMMD.....
...DDDMMMDDD..D.
..DMMDMMMMDMD.DL
..DMMDMMMMDLLDL.
..DMMDMMMMDLLL..
...DDMMMMMDDD...
....DMMMMMMD....
....DMMDDMMD....
....DDD..DDD....
................
""",
    # 1: slime (chaser)
    1: """
................
................
................
......DDDD......
....DDMMMMDD....
...DMMMMMMMMD...
..DMMLLMMLLMMD..
..DMMLDMMLDMMD..
.DMMMMMMMMMMMMD.
.DMMMMMMMMMMMMD.
.DMMMDDDDDDMMMD.
.DMMMMMMMMMMMMD.
..DMMMMMMMMMMD..
...DDDDDDDDDD...
................
................
""",
    # 2: floating eye (shooter)
    2: """
................
.....DDDDDD.....
...DDMMMMMMDD...
..DMMMMMMMMMMD..
.DMMMLLLLLLMMMD.
.DMMLLLLLLLLMMD.
DMMLLLDDDDLLLMMD
DMMLLLDDDDLLLMMD
DMMLLLDDDDLLLMMD
.DMMLLLLLLLLMMD.
.DMMMLLLLLLMMMD.
..DMMMMMMMMMMD..
...DDMMMMMMDD...
....D.D..D.D....
...D..D..D..D...
................
""",
    # 3: armoured brute (tank)
    3: """
................
..DDDDDDDDDDDD..
.DMMMMMMMMMMMMD.
.DMDDMMMMMMDDMD.
.DMDLLDMMDLLDMD.
.DMDLLDMMDLLDMD.
.DMMDDMMMMDDMMD.
.DMMMMMDDMMMMMD.
.DMMMMDDDDMMMMD.
.DMDMDMDMDMDMDD.
.DMLDLDLDLDLDMD.
.DMMMMMMMMMMMMD.
.DDMMMMMMMMMMDD.
..DMMD....DMMD..
..DDDD....DDDD..
................
""",
}

CODE = {".": 0, "M": 1, "D": 2, "L": 3}

# 5x7 font drawn inside an 8x8 cell (column 0 = leftmost pixel).
FONT = {
    " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
    "0": [".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."],
    "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
    "3": ["#####", "...#.", "..#..", "...#.", "....#", "#...#", ".###."],
    "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
    "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
    "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
    "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
    "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
    "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."],
    "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
    "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
    "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
    "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
    "F": ["#####", "#....", "#....", "####.", "#....", "#....", "#...."],
    "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"],
    "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
    "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
    "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
    "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
    "N": ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"],
    "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
    "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
    "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
    "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
    "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
    "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
    "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "#.#.#", ".#.#."],
    "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
    "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
    "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
    ":": [".....", "..#..", "..#..", ".....", "..#..", "..#..", "....."],
    "-": [".....", ".....", ".....", "#####", ".....", ".....", "....."],
    "!": ["..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."],
    ">": [".#...", "..#..", "...#.", "....#", "...#.", "..#..", ".#..."],
    ".": [".....", ".....", ".....", ".....", ".....", ".##..", ".##.."],
    "/": ["....#", "...#.", "...#.", "..#..", ".#...", ".#...", "#...."],
    # custom glyphs: 0x01 = full heart, 0x02 = empty heart
    "\x01": [".....", ".#.#.", "#####", "#####", "#####", ".###.", "..#.."],
    "\x02": [".....", ".#.#.", "#.#.#", "#...#", "#...#", ".#.#.", "..#.."],
}


def sprite_rows(art):
    lines = [l for l in art.strip("\n").split("\n")]
    assert len(lines) == 16, len(lines)
    rows = []
    for l in lines:
        assert len(l) == 16, repr(l)
        v = 0
        # pixel 0 (leftmost) goes in bits [1:0]
        for i, ch in enumerate(l):
            v |= CODE[ch] << (2 * i)
        rows.append(v)
    return rows


def gen_sprites():
    out = []
    out.append("// AUTO-GENERATED by tools/gen_assets.py -- do not edit by hand.")
    out.append("// 16x16 sprites, 2 bits per pixel. Pixel n of a row is bits [2n+1:2n].")
    out.append("// id 0 = knight, 1 = slime, 2 = eye, 3 = brute")
    out.append("module sprite_rom (")
    out.append("    input  wire [1:0] id,")
    out.append("    input  wire [3:0] row,")
    out.append("    input  wire [3:0] col,")
    out.append("    output wire [1:0] px")
    out.append(");")
    out.append("    reg [31:0] bits;")
    out.append("    always @* begin")
    out.append("        case ({id, row})")
    for sid in range(4):
        for r, v in enumerate(sprite_rows(SPRITES[sid])):
            out.append(f"            6'd{sid*16+r:<2}: bits = 32'h{v:08X};")
    out.append("            default: bits = 32'h0;")
    out.append("        endcase")
    out.append("    end")
    out.append("    assign px = bits[{col, 1'b0} +: 2];")
    out.append("endmodule")
    return "\n".join(out) + "\n"


def gen_font():
    out = []
    out.append("// AUTO-GENERATED by tools/gen_assets.py -- do not edit by hand.")
    out.append("// 8x8 font cell, 5x7 glyph. bit 7 = leftmost pixel.")
    out.append("// ASCII codes, plus 8'h01 = full heart and 8'h02 = empty heart.")
    out.append("module font_rom (")
    out.append("    input  wire [7:0] ch,")
    out.append("    input  wire [2:0] row,")
    out.append("    output reg  [7:0] bits")
    out.append(");")
    out.append("    always @* begin")
    out.append("        case ({ch, row})")
    for ch in sorted(FONT, key=ord):
        g = FONT[ch]
        assert len(g) == 7
        for r in range(8):
            line = g[r] if r < 7 else "....."
            v = 0
            for i, c in enumerate(line):
                if c == "#":
                    v |= 1 << (6 - i)  # 5 px wide, 1 px left margin
            label = repr(ch) if ch not in "\x01\x02" else ("heart" if ch == "\x01" else "empty heart")
            out.append(f"            {{8'h{ord(ch):02X}, 3'd{r}}}: bits = 8'b{v:08b}; // {label}")
    out.append("            default: bits = 8'b0;")
    out.append("        endcase")
    out.append("    end")
    out.append("endmodule")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    with open(os.path.join(SRC, "sprite_rom.v"), "w") as f:
        f.write(gen_sprites())
    with open(os.path.join(SRC, "font_rom.v"), "w") as f:
        f.write(gen_font())
    print("wrote src/sprite_rom.v and src/font_rom.v")
