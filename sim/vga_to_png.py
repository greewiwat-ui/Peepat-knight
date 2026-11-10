#!/usr/bin/env python3
"""Rebuild a 640x480 picture from raw VGA samples written by tb_top.v.

Each input line is "<hsync> <vsync> <rgb as 3 hex digits>", one per pixel clock,
starting at a VSYNC falling edge. The picture is placed using only the sync
timing (back porch 33 lines / 48 pixels), so a misaligned pipeline shows up
as a shifted image.

usage: python3 sim/vga_to_png.py sim/out/frame_005.txt [out.png]
"""
import sys
from PIL import Image

H_BP, V_BP, H_VIS, V_VIS = 48, 33, 640, 480


def main(src, dst):
    samples = []
    with open(src) as f:
        for line in f:
            h, v, c = line.split()
            samples.append((int(h), int(v), c))

    # end of the VSYNC pulse
    i = 0
    while i < len(samples) and samples[i][1] == 0:
        i += 1
    # line starts = HSYNC rising edges (end of the sync pulse) after VSYNC
    starts = [j for j in range(i + 1, len(samples))
              if samples[j][0] == 1 and samples[j - 1][0] == 0]
    lines = starts[V_BP - 1:V_BP - 1 + V_VIS]   # skip the vertical back porch
    img = Image.new("RGB", (H_VIS, V_VIS))
    px = img.load()
    for y, s in enumerate(lines):
        for x in range(H_VIS):
            k = s + H_BP + x
            if k >= len(samples):
                break
            c = samples[k][2]
            px[x, y] = tuple(int(ch, 16) * 17 for ch in c)
    img.save(dst)
    print(f"wrote {dst} ({len(lines)} lines)")


if __name__ == "__main__":
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else src.replace(".txt", ".png")
    main(src, dst)
