#!/usr/bin/env bash
# Render the demo-video clips: run sim/tb_demo.v scenes, then compose each clip
# with tools/demo_overlay.py. Usage: sim/render_demo.sh A|B   (two queues, one per core)
cd "$(dirname "$0")/.."
BIN=${BIN:-./obj_demo2/Vtb_demo}
OUT=demo_out
sim() { rm -rf sim/demo/$1; mkdir -p sim/demo/$1; $BIN +scene=$1 > sim/demo/$1.out 2>&1; echo "$(date +%T) sim $1 done" >> $OUT/progress.txt; }
clip() { python3 tools/demo_overlay.py sim/demo/$1 $2 $3 $OUT/$5.mp4 $4 && echo "$(date +%T) clip $5 done" >> $OUT/progress.txt; }
if [ "$1" = A ]; then
    sim main
    clip main 0 600 1 Scene01_Intro
    clip main 0 750 2 Scene02_Hardware
    clip main 750 1350 3 Scene03_Title_Controls
    clip main 1350 2250 4 Scene04_Move_Fight
    clip main 2250 3000 5 Scene05_Clear_Room
    sim pause;   clip pause 0 450 10 Scene10_Pause
else
    sim weapons; clip weapons 0 900 6 Scene06_Weapons_Levels
    sim rooms;   clip rooms 0 600 7 Scene07_Rooms
    sim coop;    clip coop 0 750 8 Scene08_Two_Players
    sim boss;    clip boss 0 1200 9 Scene09_Bosses
    sim over;    clip over 0 750 11 Scene11_Game_Over
fi
