#!/usr/bin/env bash
# Run every testbench. Needs iverilog; the full-game test uses Verilator
# (iverilog works too but takes ~40 s per simulated frame).
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/out

echo "== vga_sync =="
iverilog -g2005 -o sim/tb_vga.vvp sim/tb_vga_sync.v src/vga_sync.v && vvp -n sim/tb_vga.vvp

echo "== picture rooms =="
iverilog -g2005 -o sim/tb_pic.vvp sim/tb_picture_rooms.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_pic.vvp
echo "== keyboard =="
iverilog -g2005 -Isim -o sim/tb_kbd.vvp sim/tb_ps2_keyboard.v src/ps2_keyboard.v && vvp -n sim/tb_kbd.vvp

echo "== levels (EXP / outfits) =="
iverilog -g2005 -o sim/tb_lv.vvp sim/tb_levels.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_lv.vvp

echo "== new monsters (NAND, D flip-flop, 7-segment, MUX, diode, battery, transistor) =="
iverilog -g2005 -o sim/tb_m2.vvp sim/tb_monsters.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_m2.vvp

echo "== The Ping boss =="
iverilog -g2005 -o sim/tb_golem.vvp sim/tb_golem.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_golem.vvp

echo "== Pelt boss, co-op revive, the CPE Hydra =="
iverilog -g2005 -o sim/tb_prof.vvp sim/tb_prof.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_prof.vvp
iverilog -g2005 -o sim/tb_revive.vvp sim/tb_revive.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_revive.vvp
iverilog -g2005 -o sim/tb_hydra.vvp sim/tb_hydra.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_hydra.vvp

echo "== enemy AI =="
iverilog -g2005 -o sim/tb_ai.vvp sim/tb_enemy_ai.v src/game_core.v src/room_map.v src/rooms_layout.v src/lfsr.v && vvp -n sim/tb_ai.vvp

echo "== whole game (Verilator) =="
verilator --binary --timing -DSIM -O3 -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_top -Isim sim/tb_top.v src/*.v -j 4 > /dev/null
./obj_dir/Vtb_top
./obj_dir/Vtb_top +twoplayer
./obj_dir/Vtb_top +gameover
./obj_dir/Vtb_top +boss
./obj_dir/Vtb_top +zoo
./obj_dir/Vtb_top +monsters2
for s in gap club doors field seminar lab revive arsenal golemshow profshow hydrashow menu; do
    ./obj_dir/Vtb_top +$s
done

echo "== frames -> PNG =="
for f in sim/out/*.txt; do python3 sim/vga_to_png.py "$f"; done
